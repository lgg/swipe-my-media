import itertools
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import publication_router as router
import release_scope as scope
import verification_provenance as provenance

COMPONENT_FILES={"android":"android/app/src/main/Screen.kt","ios":"ios/SwipeMyMedia/UI.swift","website":"pages/index.html"}
ANDROID_VERSION="android/app/build.gradle.kts"
IOS_VERSION="ios/project.yml"
def native_versions(name,version,build):
    if name=="android":return f'versionName = "{version}"\nversionCode = {build}\n'
    return f'MARKETING_VERSION: {version}\nCURRENT_PROJECT_VERSION: {build}\n'

class ScopeTests(unittest.TestCase):
    def test_all_seven_actual_product_combinations(self):
        for count in range(1,4):
            for names in itertools.combinations(COMPONENT_FILES,count):
                paths={COMPONENT_FILES[name] for name in names}|{"README.md","docs/notes.md","CHANGELOG.md"}
                self.assertEqual(scope.publication_scope(paths),set(names))
                self.assertEqual(scope.require_scope({"publish":list(names)},paths),sorted(names))
    def test_only_documentation_and_verification_inputs_do_not_publish(self):
        self.assertEqual(scope.publication_scope({"README.md","docs/INSTALLERS.md","android/README.md","ios/notes.md",
            "android/app/src/test/java/StateTest.kt","android/app/src/androidTest/java/StateTest.kt",
            "ios/SwipeMyMediaTests/Tests.swift","shared/test-fixtures/contract.json","shared/assets/app-icon.png",
            "scripts/promote_release.py",".github/workflows/release.yml","release-intent.json","CHANGELOG.md"}),set())
    def test_actual_bundled_licenses_affect_both_native_apps(self):
        self.assertEqual(scope.publication_scope({"licenses/dependency.txt"}),{"android","ios"})
    def test_deselected_actual_changes_fail_before_merge(self):
        with self.assertRaisesRegex(ValueError,"must match"):
            scope.require_scope({"publish":["android"]},set(COMPONENT_FILES.values()))
        with self.assertRaisesRegex(ValueError,"must match"):
            scope.require_scope({"publish":["website"]},{"docs/readme.md"})

class GitRouteTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.cwd=os.getcwd()
        os.chdir(self.tmp.name)
        self.git("init","-q")
        self.git("config","user.name","Test")
        self.git("config","user.email","test@example.invalid")
        self.write(ANDROID_VERSION,native_versions("android","1.0.4",5))
        self.write(IOS_VERSION,native_versions("ios","1.0.4",5))
        self.write(".github/workflows/ci.yml","name: CI\njobs:\n  android:\n    runs-on: runner\n  ios:\n    runs-on: runner\n  website:\n    runs-on: runner\n")
        for path in COMPONENT_FILES.values():self.write(path,"first")
        self.write("README.md","readme")
        self.base=self.commit("initial")
    def tearDown(self):
        provenance.load_plan.cache_clear()
        scope.fingerprints_at.cache_clear()
        os.chdir(self.cwd)
        self.tmp.cleanup()
    def git(self,*args):return subprocess.check_output(["git",*args],text=True).strip()
    def write(self,path,value):
        p=Path(path);p.parent.mkdir(parents=True,exist_ok=True);p.write_text(value,encoding="utf-8")
    def commit(self,message):
        self.git("add","-A");self.git("commit","-qm",message);return self.git("rev-parse","HEAD")
    def intent(self,base,names,tag=None,legacy=False):
        record={"base":base,"publish":sorted(names)}
        if legacy:record["tag"]=tag
        else:record["tags"]={p:p+"-"+tag for p in names if p in ("android","ios")}
        self.write("release-intent.json",json.dumps(record))
    def push(self,before,after):
        return router.route("push",{"before":before,"after":after},after)
    def product_commit(self,names,legacy=False):
        for name in names:
            self.write(COMPONENT_FILES[name],"new "+name)
            if name in ("android","ios"):
                self.write(ANDROID_VERSION if name=="android" else IOS_VERSION,native_versions(name,"1.1.0",6))
        self.intent(self.base,names,"v1.1.0" if set(names)&{"android","ios"} else None,legacy=legacy)
        return self.commit("verified product release")
    def test_automatic_combined_and_site_only(self):
        for names in (["website"],["android"],["ios"],["android","ios"],["android","website"],["ios","website"],["android","ios","website"]):
            self.git("reset","--hard",self.base)
            source=self.product_commit(names)
            with patch.object(router,"find_verified",return_value="19") as find:
                result=self.push(self.base,source)
                self.assertEqual(result["scope"],",".join(sorted(names)))
                self.assertEqual(result["source_sha"],source)
                self.assertEqual(find.call_args.args[0],source)
                self.assertEqual(find.call_count,1)
    def test_same_numeric_version_releases_sequentially_in_either_order(self):
        for first,second in (("android","ios"),("ios","android")):
            self.git("reset","--hard",self.base)
            before=self.base
            for name in (first,second):
                self.write(COMPONENT_FILES[name],"new "+name)
                self.write(ANDROID_VERSION if name=="android" else IOS_VERSION,native_versions(name,"1.2.0",6))
                self.intent(before,[name],"v1.2.0")
                head=self.commit(name+" 1.2.0")
                with patch.object(router,"find_verified",return_value="19") as find:
                    result=self.push(before,head)
                    self.assertEqual(result["scope"],name)
                    self.assertEqual(find.call_args.args[1]["tags"],{name:name+"-v1.2.0"})
                before=head

    def test_docs_only_with_stale_intent_does_not_even_look_for_ci(self):
        source=self.product_commit(["android"])
        self.write("docs/notes.md","doc-only change")
        head=self.commit("docs")
        with patch.object(router,"find_verified") as find:
            self.assertIsNone(self.push(source,head))
            find.assert_not_called()
    def test_site_only_needs_no_application_versions_or_tag(self):
        source=self.product_commit(["website"])
        self.assertEqual(router.actual_intent(source,{"website"},self.base)["tags"],{})
    def test_unadvanced_version_or_stale_base_refused(self):
        self.write(COMPONENT_FILES["android"],"new")
        self.intent(self.base,["android"],"v1.1.0")
        head=self.commit("forgot to increment version")
        with self.assertRaisesRegex(ValueError,"advance"):
            self.push(self.base,head)
        self.git("reset","--hard",self.base)
        first=self.product_commit(["website"])
        self.write(COMPONENT_FILES["website"],"later")
        second=self.commit("forgot to update intent")
        with self.assertRaisesRegex(ValueError,"base differs"):
            self.push(first,second)
    def repair(self,source,request_names=None,with_product_change=False):
        request_names=request_names or ["android","ios","website"]
        self.intent(source,[])
        self.write("release-recovery.json",json.dumps({"source":source,"ci_run_id":"19","scope":request_names}))
        self.write("scripts/repair.py","verified infrastructure patch")
        if with_product_change:self.write(COMPONENT_FILES["android"],"not verified product")
        return self.commit("restore automatic release")
    def test_recovery_keeps_original_tree_and_separately_proves_shared_repair(self):
        source=self.product_commit(["android","ios","website"],legacy=True)
        head=self.repair(source)
        before,after=scope.fingerprints_at(source),scope.fingerprints_at(head)
        self.assertEqual({k for k in before if before[k]!=after[k]},{"shared"})
        with patch.object(router,"find_verified",side_effect=["19","20"]) as find, \
             patch.object(router,"api",return_value={"head_sha":head,"head_branch":"verify/repair"}), \
             patch.object(router,"collect_verified",return_value=({"publish":[]},{"shared":{"run_id":"20"}})):
            result=self.push(source,head)
            self.assertEqual((result["source_sha"],result["run_id"],result["scope"]),(source,"19","android,ios,website"))
            self.assertEqual(result["repair_branch"],"verify/repair")
            self.assertEqual([x.args[0] for x in find.call_args_list],[source,head])
        self.write("docs/new.md","documentation only")
        doc=self.commit("do not replay recovery")
        with patch.object(router,"find_verified") as find:
            self.assertIsNone(self.push(head,doc))
            find.assert_not_called()
    def test_recovery_refuses_new_product_or_wrong_run(self):
        source=self.product_commit(["android","ios","website"])
        head=self.repair(source,with_product_change=True)
        with self.assertRaisesRegex(ValueError,"cannot be combined"):
            self.push(source,head)
        self.git("reset","--hard",source)
        head=self.repair(source)
        with self.assertRaisesRegex(ValueError,"does not match"):
            scope.recovery_source(head,"20",["android","ios","website"])
        with patch.object(router,"find_verified",side_effect=["19","20"]), \
             patch.object(router,"api",return_value={"head_sha":head,"head_branch":"verify/repair"}), \
             patch.object(router,"collect_verified",return_value=({"publish":[]},{})):
            with self.assertRaisesRegex(ValueError,"shared verification"):
                self.push(source,head)
    def test_exact_verified_tree_selected_not_merely_latest_success(self):
        source=self.product_commit(["website"])
        self.git("commit","--allow-empty","-qm","same tree different SHA")
        alternate=self.git("rev-parse","HEAD")
        metadata=router.actual_intent(source,{"website"},self.base)
        tree=self.git("rev-parse",source+"^{tree}")
        def candidate(i,sha):
            return {"id":i,"head_sha":sha,"path":".github/workflows/ci.yml","head_repository":{"full_name":provenance.REPO},"head_branch":"verify/test","conclusion":"success"}
        plan={"base":metadata["base"],"publish":["website"],"tags":{},"tree":tree}
        with patch.object(router,"paged",return_value=[candidate(30,self.base),candidate(29,alternate)]),patch.object(router,"load_plan",return_value=({},plan,{})):
            self.assertEqual(router.find_verified(source,metadata),"29")
        with patch.object(router,"paged",return_value=[candidate(30,self.base)]):
            with self.assertRaisesRegex(ValueError,"No successful exact-tree"):
                router.find_verified(source,metadata)

if __name__=="__main__":unittest.main()
