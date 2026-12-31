import importlib.util
import json
import plistlib
import tempfile
import sys
import unittest
import zipfile
from pathlib import Path

sys.path.insert(0,str(Path(__file__).parents[1]))
SPEC=importlib.util.spec_from_file_location("metadata",Path(__file__).parents[1]/"generate_release_metadata.py")
M=importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(M)

class ReleaseMetadataTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.path=Path(self.temp.name)
        (self.path/"SwipeMyMedia-android.apk").write_bytes(b"synthetic test APK")
        self.ipa=self.path/"SwipeMyMedia-ios.ipa"
        with zipfile.ZipFile(self.ipa,"w") as archive:
            archive.writestr("Payload/SwipeMyMedia.app/Info.plist",plistlib.dumps({
                "CFBundleIdentifier":M.BUNDLE,"CFBundleShortVersionString":"1.0.0","CFBundleVersion":"1","MinimumOSVersion":"16.0"
            }))
    def tearDown(self):
        self.temp.cleanup()
    def test_metadata_uses_real_size_and_version(self):
        output=self.path/"pages"
        M.generate("v1.0.0",self.path,output)
        source=json.loads((output/"source.json").read_text())
        self.assertEqual(source["subtitle"], "Sort photos and videos with a swipe")
        self.assertEqual(source["description"], source["subtitle"])
        version=source["apps"][0]["versions"][0]
        self.assertEqual(version["size"],self.ipa.stat().st_size)
        self.assertEqual(version["version"],"1.0.0")
        self.assertEqual(version["buildVersion"],"1")
        self.assertEqual(version["minOSVersion"],"16.0")
        self.assertNotIn("marketplaceID",source["apps"][0])
        self.assertIn(M.digest(self.ipa),(self.path/"SHA256SUMS.txt").read_text())
    def test_mixed_partial_metadata_cannot_fall_back_to_legacy(self):
        with self.assertRaisesRegex(ValueError,"Incomplete independent"):
            M.normalize({"tag":"v1.0.0","android":{"tag":"v1.1.0"},"apk":{},"ipa":{}})
    def test_reject_prerelease_and_wrong_version(self):
        for tag in ["v1.0.0-rc1","v1.0.1"]:
            with self.assertRaises(ValueError):M.generate(tag,self.path,self.path/"pages")
    def test_independent_release_sequence(self):
        combined=self.path/"combined"
        M.generate("v1.0.0",self.path,combined)
        old_source=(combined/"source.json").read_bytes()
        android=self.path/"android";android.mkdir()
        (android/"SwipeMyMedia-android.apk").write_bytes(b"second APK")
        aout=self.path/"aout"
        M.generate({"android":"android-v1.2.0"},android,aout,combined/"source.json",combined/"release.json",["android"])
        self.assertEqual((aout/"source.json").read_bytes(),old_source)
        a=json.loads((aout/"release.json").read_text())
        self.assertEqual(a["android"]["tag"],"android-v1.2.0")
        self.assertEqual(a["ios"]["tag"],"v1.0.0")
        self.assertNotIn("ios.ipa",(android/"SHA256SUMS.txt").read_text())
        ios=self.path/"ios";ios.mkdir()
        with zipfile.ZipFile(ios/"SwipeMyMedia-ios.ipa","w") as archive:
            archive.writestr("Payload/SwipeMyMedia.app/Info.plist",plistlib.dumps({
                "CFBundleIdentifier":M.BUNDLE,"CFBundleShortVersionString":"1.2.0","CFBundleVersion":"2","MinimumOSVersion":"16.0"
            }))
        iout=self.path/"iout"
        M.generate({"ios":"ios-v1.2.0"},ios,iout,aout/"source.json",aout/"release.json",["ios"])
        i=json.loads((iout/"release.json").read_text())
        self.assertEqual(i["android"],a["android"])
        self.assertEqual(i["ios"]["tag"],"ios-v1.2.0")
        source=json.loads((iout/"source.json").read_text())
        self.assertEqual([v["version"] for v in source["apps"][0]["versions"]],["1.2.0","1.0.0"])
        self.assertNotIn("android.apk",(ios/"SHA256SUMS.txt").read_text())
        self.assertEqual(i["android"]["version"],"1.2.0")
        self.assertEqual(i["ios"]["version"],"1.2.0")
        self.assertIn("/ios-v1.2.0/",source["apps"][0]["versions"][0]["downloadURL"])
        self.assertIn("/v1.0.0/",source["apps"][0]["versions"][1]["downloadURL"])
        site=self.path/"site";site.mkdir()
        M.generate(None,site,site,iout/"source.json",iout/"release.json",[])
        self.assertEqual((site/"release.json").read_bytes(),(iout/"release.json").read_bytes())
        self.assertEqual((site/"source.json").read_bytes(),(iout/"source.json").read_bytes())

    def test_combined_prefixed_releases_have_separate_checksums_and_numeric_versions(self):
        out=self.path/"pages"
        tags={"android":"android-v1.3.0","ios":"ios-v1.0.0"}
        M.generate(tags,self.path,out)
        metadata=M.normalize(json.loads((out/"release.json").read_text()))
        self.assertEqual(metadata["android"]["version"],"1.3.0")
        self.assertEqual(metadata["ios"]["version"],"1.0.0")
        self.assertFalse((self.path/"SHA256SUMS.txt").exists())
        for p,tag in tags.items():
            lines=(self.path/"checksums"/tag/"SHA256SUMS.txt").read_text().splitlines()
            self.assertEqual(len(lines),1)
            self.assertEqual(lines[0].split()[0],metadata[p]["sha256"])
            self.assertTrue(lines[0].endswith(".apk" if p=="android" else ".ipa"))
        for bad in ({"android":"ios-v1.3.0","ios":"ios-v1.0.0"},{"android":"android-v1.3.0","ios":"v1.0.0"}):
            with self.assertRaises(ValueError):M.generate(bad,self.path,out)

    def test_platform_only_requires_verified_prior(self):
        self.ipa.unlink()
        with self.assertRaises(ValueError):M.generate("v1.0.1",self.path,self.path/"pages",scope=["android"])

    def test_requires_both_artifacts(self):
        self.ipa.unlink()
        with self.assertRaises(ValueError):M.generate("v1.0.0",self.path,self.path/"pages")

if __name__=="__main__":
    unittest.main()
