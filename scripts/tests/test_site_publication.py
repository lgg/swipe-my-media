import hashlib
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from site_publication import preserve_website, write_manifest

class SitePublicationTests(unittest.TestCase):
    def test_preserve_deployed_inventory_not_unselected_branch(self):
        with tempfile.TemporaryDirectory() as t:
            old=Path.cwd()
            try:
                os.chdir(t)
                root=Path("pages");root.mkdir()
                (root/"new.html").write_bytes(b"not authorized")
                (root/"release.json").write_bytes(b"metadata")
                published={"index.html":b"original","old.css":b"old"}
                manifest={"schema":1,"files":{k:hashlib.sha256(v).hexdigest() for k,v in published.items()}}
                def fetch(name,path):
                    path.write_bytes(json.dumps(manifest).encode() if name=="site-manifest.json" else published[name])
                preserve_website(root,"base",fetch)
                self.assertFalse((root/"new.html").exists())
                self.assertEqual((root/"old.css").read_bytes(),b"old")
                self.assertEqual((root/"release.json").read_bytes(),b"metadata")
                write_manifest(root)
                self.assertEqual(json.loads((root/"site-manifest.json").read_text()),manifest)
                published["old.css"]=b"corrupt"
                with self.assertRaises(ValueError):preserve_website(root,"base",fetch)
            finally:os.chdir(old)
