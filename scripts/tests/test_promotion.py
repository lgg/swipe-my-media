import sys
import tempfile
import unittest
from unittest.mock import patch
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

    def _platform_artifacts(self,root,tags):
        from generate_release_metadata import write_release_checksums
        from promote_release import NAMES
        root.mkdir()
        selected=[]
        for p in tags:
            path=root/NAMES[p];path.write_bytes(p.encode());selected.append((p,path))
        write_release_checksums(root,tags,selected)

    def test_combined_preflights_then_publishes_separate_releases(self):
        from promote_release import promote_releases
        tags={"android":"android-v1.2.0","ios":"ios-v1.2.0"}
        with tempfile.TemporaryDirectory() as d:
            root=Path(d)/"artifacts";self._platform_artifacts(root,tags)
            with patch("promote_release.api",return_value=[]),patch("promote_release.git",return_value=""),patch("promote_release.gh") as gh:
                promote_releases(tags,root,SHA,TREE)
                calls=[c.args for c in gh.call_args_list]
            self.assertEqual([x[:2] for x in calls],[("release","create"),("release","create"),("release","edit"),("release","edit")])
            car,cio=calls[:2]
            self.assertEqual(car[2],"android-v1.2.0");self.assertEqual(cio[2],"ios-v1.2.0")
            self.assertIn("--target",car);self.assertIn(SHA,car);self.assertIn(SHA,cio)
            for call,p in [(car,"android"),(cio,"ios")]:
                paths=[Path(v) for v in call if v.startswith(str(root))]
                self.assertEqual({q.name for q in paths},{"SHA256SUMS.txt","SwipeMyMedia-android.apk" if p=="android" else "SwipeMyMedia-ios.ipa"})
                self.assertEqual(len(next(q for q in paths if q.name=="SHA256SUMS.txt").read_text().splitlines()),1)
            self.assertEqual(calls[-2],("release","edit","ios-v1.2.0","--draft=false","--latest=false"))
            self.assertEqual(calls[-1],("release","edit","android-v1.2.0","--draft=false","--latest=true"))

    def test_bad_second_tag_prevents_any_draft_or_publication(self):
        from promote_release import promote_releases
        tags={"android":"android-v1.2.0","ios":"ios-v1.2.0"}
        with tempfile.TemporaryDirectory() as d:
            root=Path(d)/"artifacts";self._platform_artifacts(root,tags)
            def git(*args):
                if args[:2]==("ls-remote","--tags"):return "existing" if args[-1].endswith("ios-v1.2.0") else ""
                if args[0]=="rev-parse":return "different-tree"
                return ""
            with patch("promote_release.api",return_value=[]),patch("promote_release.git",side_effect=git),patch("promote_release.gh") as gh:
                with self.assertRaisesRegex(ValueError,"different source tree"):promote_releases(tags,root,SHA,TREE)
                gh.assert_not_called()

    def test_partial_promotion_retry_keeps_published_ios_immutable(self):
        from promote_release import promote_releases,NAMES
        tags={"android":"android-v1.2.0","ios":"ios-v1.2.0"}
        with tempfile.TemporaryDirectory() as d:
            root=Path(d)/"artifacts";self._platform_artifacts(root,tags)
            published={"tag_name":tags["ios"],"draft":False,"prerelease":False,"assets":[{"name":n} for n in ("SHA256SUMS.txt",NAMES["ios"])]}
            def git(*args):
                if args[:2]==("ls-remote","--tags"):return "exists" if args[-1].endswith(tags["ios"]) else ""
                if args[0]=="rev-parse":return TREE
                return ""
            def gh(*args):
                if args[:2]==("release","download"):
                    dest=Path(args[args.index("--dir")+1]);name=args[args.index("--pattern")+1]
                    origin=root/"release-assets"/tags["ios"]/name
                    (dest/name).write_bytes(origin.read_bytes())
                return ""
            with patch("promote_release.api",return_value=[published]),patch("promote_release.git",side_effect=git),patch("promote_release.gh",side_effect=gh) as calls:
                promote_releases(tags,root,SHA,TREE)
            writes=[c.args for c in calls.call_args_list if c.args[:2]!=("release","download")]
            self.assertEqual([x[:3] for x in writes],[("release","create",tags["android"]),("release","edit",tags["android"])])

    def test_version_cannot_be_retagged_or_reused_with_changed_build(self):
        from promote_release import validate_component_update
        old={"tag":"v1.1.0","version":"1.1.0","downloadURL":"old","sha256":"a","bytes":10,"buildVersion":"6"}
        validate_component_update(old,old)
        for new in ({**old,"tag":"android-v1.1.0"},{**old,"sha256":"b"},{**old,"version":"1.0.9"},{**old,"version":"1.2.0","buildVersion":"6"}):
            with self.assertRaises(ValueError):validate_component_update(old,new)
        validate_component_update(old,{**old,"tag":"android-v1.2.0","version":"1.2.0","downloadURL":"new","sha256":"b","buildVersion":"7"})

    def test_platform_checksum_must_contain_only_its_artifact(self):
        from verify_publication import verify_checksum_manifest
        row={"tag":"android-v1.2.0","sha256":"a"*64}
        apk=row["sha256"]+"  SwipeMyMedia-android.apk\n"
        ipa="b"*64+"  SwipeMyMedia-ios.ipa\n"
        verify_checksum_manifest("android",row,"SwipeMyMedia-android.apk",apk)
        with self.assertRaisesRegex(ValueError,"checksum mismatch"):
            verify_checksum_manifest("android",row,"SwipeMyMedia-android.apk",apk+ipa)
        verify_checksum_manifest("android",{**row,"tag":"v1.1.0"},"SwipeMyMedia-android.apk",apk+ipa)

    def test_unselected_published_binary_not_redownloaded_with_verified_digest(self):
        from verify_publication import needs_binary_verification
        row={"sha256":"a"*64};asset={"digest":"sha256:"+row["sha256"]}
        self.assertFalse(needs_binary_verification("android",{"ios"},asset,row))
        self.assertFalse(needs_binary_verification("ios",{"website"},asset,row))
        self.assertTrue(needs_binary_verification("ios",{"ios"},asset,row))
        self.assertTrue(needs_binary_verification("android",{"website"},{},row))
        with self.assertRaisesRegex(ValueError,"checksum mismatch"):
            needs_binary_verification("android",{"website"},{"digest":"sha256:"+"b"*64},row)
