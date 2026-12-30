import sys
import tempfile
import unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from promote_release import required_jobs,check_artifact_provenance,verify_existing_assets

SHA="a"*40
TREE="b"*40
def job(name,conclusion="success",sha=SHA):
    return {"name":name,"conclusion":conclusion,"head_sha":sha}

class PromotionTests(unittest.TestCase):
    def setUp(self):
        self.plan={"checks":["android","ios","website"],"run_attempt":1}
        self.first=[job("plan"),job("shared"),job("android"),job("ios","failure"),job("website")]
    def test_retry_reuses_compatible_jobs_only(self):
        latest=required_jobs(self.plan,SHA,{1:self.first,2:[job("ios")]})
        self.assertEqual(latest["android"][0],1)
        self.assertEqual(latest["ios"][0],2)
        self.assertEqual(latest["website"][0],1)
    def test_missing_failed_or_skipped_required_job_fails(self):
        for later in ([],[job("ios","failure")],[job("ios","skipped")]):
            with self.assertRaises(ValueError):
                required_jobs(self.plan,SHA,{1:self.first,2:later})
    def test_mixed_sha_and_plan_attempt_fail(self):
        with self.assertRaises(ValueError):
            required_jobs(self.plan,SHA,{1:self.first,2:[job("ios",sha="c"*40)]})
        with self.assertRaises(ValueError):
            required_jobs(self.plan,SHA,{1:self.first,2:[job("ios"),job("plan")]})
    def test_independent_site_jobs_need_no_native(self):
        p={"checks":["website"],"run_attempt":1}
        self.assertEqual(set(required_jobs(p,SHA,{1:[job("plan"),job("shared"),job("website")]})),{"plan","shared","website"})
    def test_artifact_attempt_and_revision(self):
        with tempfile.TemporaryDirectory() as d:
            root=Path(d)
            for k,v in (("sha",SHA),("tree",TREE),("attempt","2")):
                (root/f"android-{k}.txt").write_text(v)
            check_artifact_provenance(root,"android",SHA,TREE,2)
            for sha,tree,attempt in ((SHA,TREE,1),("c"*40,TREE,2),(SHA,"c"*40,2)):
                with self.assertRaises(ValueError):
                    check_artifact_provenance(root,"android",sha,tree,attempt)

    def test_expansion_runs_only_missing_check(self):
        from verification_provenance import expansion
        baseline=dict(sha=SHA,tree=TREE,base="c"*40,publish=["android"],tag="v1.1.0",versions={"android":["1.1.0",6],"ios":["1.0.4",5]},checks=["android"])
        self.assertEqual(expansion(baseline,baseline,{"website"}),(["android","website"],["website"]))
        for extra in (set(),{"android"},{"unknown"}):
            with self.assertRaises(ValueError):expansion(baseline,baseline,extra)
        with self.assertRaises(ValueError):expansion({**baseline,"tree":"d"*40},baseline,{"ios"})
        plan={"checks":["android","website"],"execute":["website"],"run_attempt":1}
        self.assertEqual(set(required_jobs(plan,SHA,{1:[job("plan"),job("website"),job("android","skipped"),job("shared","skipped")]})),{"plan","website","android","shared"})

    def test_existing_public_tag_is_immutable_and_draft_is_resumable(self):
        names={"SwipeMyMedia-android.apk","SHA256SUMS.txt"}
        with tempfile.TemporaryDirectory() as d:
            root=Path(d);artifacts=root/"artifacts";artifacts.mkdir()
            for name in names:(artifacts/name).write_bytes(name.encode())
            def release(present,draft=False,prerelease=False):
                return {"assets":[{"name":name} for name in present],"draft":draft,"prerelease":prerelease}
            def matching(name,dest):(dest/name).write_bytes((artifacts/name).read_bytes())
            self.assertEqual(verify_existing_assets(release(names),names,artifacts,root/"same",matching),names)
            self.assertEqual(verify_existing_assets(release({"SHA256SUMS.txt"},draft=True),names,artifacts,root/"draft",matching),{"SHA256SUMS.txt"})
            for i,bad in enumerate((release({"SHA256SUMS.txt"}),release(names|{"SwipeMyMedia-ios.ipa"}),release(names,prerelease=True))):
                with self.assertRaisesRegex(ValueError,"scope differs"):
                    verify_existing_assets(bad,names,artifacts,root/str(i),matching)
            with self.assertRaisesRegex(ValueError,"asset differs"):
                verify_existing_assets(release(names),names,artifacts,root/"different",lambda name,dest:(dest/name).write_bytes(b"changed"))

    def test_unselected_published_binary_not_redownloaded_with_verified_digest(self):
        from verify_publication import needs_binary_verification
        row={"sha256":"a"*64};asset={"digest":"sha256:"+row["sha256"]}
        self.assertFalse(needs_binary_verification("android",{"ios"},asset,row))
        self.assertFalse(needs_binary_verification("ios",{"website"},asset,row))
        self.assertTrue(needs_binary_verification("ios",{"ios"},asset,row))
        self.assertTrue(needs_binary_verification("android",{"website"},{},row))
        with self.assertRaisesRegex(ValueError,"checksum mismatch"):
            needs_binary_verification("android",{"website"},{"digest":"sha256:"+"b"*64},row)
