"""Preserve the deployed website independently from generated app metadata."""
import hashlib
import json
import subprocess
import urllib.error
import urllib.parse
from pathlib import Path, PurePosixPath

MANIFEST="site-manifest.json"
GENERATED={"source.json","release.json",MANIFEST}
def inventory(root):
    return {p.relative_to(root).as_posix():hashlib.sha256(p.read_bytes()).hexdigest()
            for p in root.rglob("*") if p.is_file() and p.relative_to(root).as_posix() not in GENERATED}

def checked_path(name):
    p=PurePosixPath(name)
    if p.is_absolute() or ".." in p.parts or name in GENERATED or not p.parts or "\\" in name:
        raise ValueError("Invalid deployed site path")
    return p

def preserve_website(root,base,fetch):
    """Use prior deployment inventory; legacy site uses base tree paths + public bytes."""
    manifest=Path("prior-site-manifest.json")
    try:
        fetch(MANIFEST,manifest)
    except urllib.error.HTTPError as error:
        if error.code!=404:raise
        raw=subprocess.check_output(["git","ls-tree","-r","--name-only",base,"pages"],text=True)
        files={p.removeprefix("pages/"):None for p in raw.splitlines() if p.removeprefix("pages/") not in GENERATED}
    else:
        data=json.loads(manifest.read_text())
        if data.get("schema")!=1:raise ValueError("Invalid site manifest")
        files=data["files"]
    if not files or "index.html" not in files:raise ValueError("Cannot establish prior website inventory")
    for p in root.rglob("*"):
        if p.is_file() and p.relative_to(root).as_posix() not in GENERATED:p.unlink()
    for name,expected in files.items():
        path=root/checked_path(name)
        path.parent.mkdir(parents=True,exist_ok=True)
        fetch(urllib.parse.quote(name,safe="/"),path)
        if expected is not None and hashlib.sha256(path.read_bytes()).hexdigest()!=expected:
            raise ValueError("Deployed site content does not match manifest: "+name)
    if set(inventory(root))!=set(files):raise ValueError("Website inventory changed unexpectedly")

def write_manifest(root):
    (root/MANIFEST).write_text(json.dumps({"schema":1,"files":inventory(root)},sort_keys=True,indent=2)+"\n",encoding="utf-8")
