import importlib.util
import json
import plistlib
import tempfile
import unittest
import zipfile
from pathlib import Path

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
    def test_reject_prerelease_and_wrong_version(self):
        for tag in ["v1.0.0-rc1","v1.0.1"]:
            with self.assertRaises(ValueError):M.generate(tag,self.path,self.path/"pages")
    def test_requires_both_artifacts(self):
        self.ipa.unlink()
        with self.assertRaises(ValueError):M.generate("v1.0.0",self.path,self.path/"pages")

if __name__=="__main__":
    unittest.main()
