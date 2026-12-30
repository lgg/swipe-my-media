import sys
import unittest
from unittest.mock import patch
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import component_inputs as inputs
import verification_provenance as provenance
import release_plan

A="a"*40
B="b"*40
T="c"*40
BASE="d"*40
BRANCH="verify/v1.1.0"
def workflow(plan="old",android="android-build",ios="ios-build",site="site-check",shared="shared-check",group="by-sha"):
    return f"""name: CI
on:
  push:
    branches: ['verify/**']
concurrency:
  group: {group}
permissions:
  contents: read
jobs:
  plan:
    steps:
      - run: {plan}
  android:
    needs: plan
    if: needs.plan.outputs.android == 'true'
    steps:
      - run: {android}
  ios:
    needs: plan
    if: needs.plan.outputs.ios == 'true'
    steps:
      - run: {ios}
  shared:
    steps:
      - run: {shared}
  website:
    steps:
      - run: {site}
"""
def manifest(wf=None,**changes):
    wf=wf or workflow()
    data={"android/app/build.gradle.kts":"a","ios/project.yml":"i","pages/install.js":"w",
          "shared/test-fixtures/catalog-contract.json":"s","licenses/LICENSE":"l",
          "scripts/release_plan.py":"p","scripts/tests/test_contract.py":"t",
          ".github/workflows/ci.yml":wf,"docs/RELEASE_1.1.0_AUDIT.md":"old"}
    data.update(changes)
    return inputs.fingerprints(data,wf)

def job(name,sha=A,conclusion="success"):
    return {"name":name,"head_sha":sha,"conclusion":conclusion}
def target():
    return dict(schema=2,sha=B,tree="e"*40,base=BASE,publish=["android","ios","website"],checks=["android","ios","website"],
                tag="v1.1.0",versions={"android":["1.1.0",6],"ios":["1.1.0",6]},fingerprints=manifest(),run_id="20",run_attempt=1,shared_required=True)
def candidate(id=10,sha=A):
    return {"id":id,"head_sha":sha,"path":".github/workflows/ci.yml","head_repository":{"full_name":provenance.REPO},
            "head_branch":BRANCH,"conclusion":"failure","status":"completed"}
class InputTests(unittest.TestCase):
    def test_ios_only_fix_does_not_invalidate_android_or_website(self):
        changed=inputs.affected(manifest(),manifest(**{"ios/project.yml":"fix"}))
        self.assertEqual(changed,{"ios","shared"})
    def test_planner_fix_keeps_native_and_site_jobs_compatible(self):
        changed=inputs.affected(manifest(),manifest(workflow(plan="new",group="by-branch"),**{"scripts/release_plan.py":"new"}))
        self.assertEqual(changed,{"shared"})
    def test_native_job_recipe_and_global_permissions(self):
        self.assertEqual(inputs.affected(manifest(),manifest(workflow(ios="ios-new"))),{"ios","shared"})
        self.assertEqual(inputs.affected(manifest(),manifest(workflow().replace("contents: read","contents: write"))),inputs.JOBS)
    def test_shared_library_and_unknown_root_inputs_invalidate_all(self):
        for path in ("shared/test-fixtures/catalog-contract.json","licenses/LICENSE","new-build-config"):
            self.assertEqual(inputs.affected(manifest(),manifest(**{path:"changed"})),inputs.JOBS)
    def test_site_only_and_unrelated_docs(self):
        self.assertEqual(inputs.affected(manifest(),manifest(**{"pages/install.js":"new"})),{"website","shared"})
        self.assertEqual(inputs.affected(manifest(),manifest(**{"docs/RELEASE_1.1.0_AUDIT.md":"new"})),set())

class ReuseTests(unittest.TestCase):
    def setUp(self):
        self.target=target()
        self.plan={**self.target,"sha":A,"tree":T,"run_id":"10","execute":["android","ios","website","shared"]}
        self.jobs={k:(1,job(k)) for k in ("plan","android","ios","website","shared")}
        self.jobs["ios"]=(1,job("ios",conclusion="failure"))
    def test_failed_parent_can_supply_successful_android_and_website(self):
        with patch.object(provenance,"load_plan",return_value=(candidate(),self.plan,self.jobs)), \
             patch.object(provenance,"fingerprints_at",return_value=manifest()), \
             patch.object(provenance.subprocess,"run") as git, \
             patch.object(provenance,"native_artifact",return_value={"artifact_id":123,"artifact_digest":"sha256:abc"}):
            git.return_value.returncode=0
            proofs=provenance.select_reuse(self.target,BRANCH,[candidate()],{"android","ios","website","shared"})
            self.assertEqual(set(proofs),{"android","website","shared"})
            self.assertEqual(proofs["android"]["sha"],A)
            self.assertEqual(proofs["android"]["artifact_id"],123)
    def test_input_change_or_expired_artifact_never_reused(self):
        with patch.object(provenance,"load_plan",return_value=(candidate(),self.plan,self.jobs)), \
             patch.object(provenance,"fingerprints_at",return_value=manifest(**{"ios/project.yml":"fix"})), \
             patch.object(provenance.subprocess,"run") as git, \
             patch.object(provenance,"native_artifact",side_effect=ValueError("expired")):
            git.return_value.returncode=0
            self.assertEqual(set(provenance.select_reuse(self.target,BRANCH,[candidate()],{"android","ios","website","shared"})),{"website"})
    def test_wrong_ancestor_or_branch_never_reused(self):
        with patch.object(provenance,"load_plan",return_value=(candidate(),self.plan,self.jobs)),patch.object(provenance.subprocess,"run") as git:
            git.return_value.returncode=1
            with self.assertRaises(ValueError):provenance.direct_proof("10","android",self.target,BRANCH)
            with self.assertRaises(ValueError):provenance.direct_proof("10","android",self.target,"verify/other")
    def test_skipped_job_never_authorizes_reuse(self):
        self.jobs["android"]=(1,job("android",conclusion="skipped"))
        with patch.object(provenance,"load_plan",return_value=(candidate(),self.plan,self.jobs)),patch.object(provenance.subprocess,"run") as git,patch.object(provenance,"fingerprints_at",return_value=manifest()):
            git.return_value.returncode=0
            with self.assertRaises(ValueError):provenance.direct_proof("10","android",self.target,BRANCH)
    def test_final_plan_revalidates_exact_proof_not_only_claim(self):
        plan={**self.target,"execute":["shared"],"checks":["android"],"reuse":{"android":{"run_id":"10","attempt":1,"sha":A,"tree":T,"input":"forged"}}}
        run={**candidate(20,B),"conclusion":"success"}
        jobs={"shared":(1,job("shared",B))}
        with patch.object(provenance,"load_plan",return_value=(run,plan,jobs)),patch.object(provenance,"direct_proof",return_value={"run_id":"10","attempt":1,"sha":A,"tree":T,"input":"actual"}):
            with self.assertRaisesRegex(ValueError,"Reused proof differs"):provenance.collect_verified("20",B,plan["tree"])
    def test_new_sha_plan_skips_all_compatible_successes(self):
        t=self.target
        reused={x:{"run_id":"10"} for x in ("android","website","shared")}
        with patch.dict("os.environ",{"GITHUB_REF":"refs/heads/"+BRANCH,"PRIOR_RUN_ID":"","ADDITIONAL_CHECKS":""}),patch.object(release_plan,"paged",side_effect=[[],[candidate()]]),patch.object(release_plan,"select_reuse",return_value=reused):
            result=release_plan.schedule(t)
            self.assertEqual(result["execute"],["ios"])
            self.assertEqual(set(result["reuse"]),set(reused))
    def test_same_sha_duplicate_rejected(self):
        t=self.target
        with patch.dict("os.environ",{"GITHUB_REF":"refs/heads/"+BRANCH,"PRIOR_RUN_ID":"","ADDITIONAL_CHECKS":""}),patch.object(release_plan,"paged",return_value=[candidate(19,B)]):
            with self.assertRaisesRegex(ValueError,"Verification exists"):release_plan.schedule(t)

    def test_android_fix_keeps_ios_and_site_from_prior_combined_success(self):
        self.target["fingerprints"]=manifest(**{"android/app/build.gradle.kts":"changed"})
        self.jobs["ios"]=(1,job("ios"))
        with patch.object(provenance,"load_plan",return_value=(candidate(),self.plan,self.jobs)), \
             patch.object(provenance,"fingerprints_at",return_value=manifest()), \
             patch.object(provenance.subprocess,"run") as git, \
             patch.object(provenance,"native_artifact",return_value={"artifact_id":123,"artifact_digest":"sha256:"+"a"*64}):
            git.return_value.returncode=0
            proofs=provenance.select_reuse(self.target,BRANCH,[candidate()],{"android","ios","website","shared"})
            self.assertEqual(set(proofs),{"ios","website"})
    def test_website_fix_keeps_both_native_artifacts(self):
        self.target["fingerprints"]=manifest(**{"pages/install.js":"changed"})
        self.jobs["ios"]=(1,job("ios"))
        with patch.object(provenance,"load_plan",return_value=(candidate(),self.plan,self.jobs)), \
             patch.object(provenance,"fingerprints_at",return_value=manifest()), \
             patch.object(provenance.subprocess,"run") as git, \
             patch.object(provenance,"native_artifact",return_value={"artifact_id":123,"artifact_digest":"sha256:"+"a"*64}):
            git.return_value.returncode=0
            proofs=provenance.select_reuse(self.target,BRANCH,[candidate()],{"android","ios","website","shared"})
            self.assertEqual(set(proofs),{"android","ios"})
