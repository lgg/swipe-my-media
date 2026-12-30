"""Verify the Pages result against the authorized generated metadata and release assets."""
import hashlib
import json
import urllib.parse
import os
import subprocess
import time
import urllib.request
from pathlib import Path
from generate_release_metadata import BASE, digest, normalize

def fetch(name):
    with urllib.request.urlopen(BASE+name,timeout=30) as response:
        return response.read()

def needs_binary_verification(platform,selected,asset,row):
    published_digest=asset.get("digest")
    if published_digest and published_digest!="sha256:"+row["sha256"]:
        raise ValueError("Published checksum mismatch")
    return platform in selected or not published_digest

def main():
    directory=Path("expected")
    expected=json.loads((directory/"pages/release.json").read_text())
    source=(directory/"pages/source.json").read_bytes()
    manifest=(directory/"pages/site-manifest.json").read_bytes()
    for attempt in range(12):
        try:
            if fetch("release.json")== (directory/"pages/release.json").read_bytes() and fetch("source.json")==source and fetch("site-manifest.json")==manifest:
                break
        except Exception:
            pass
        time.sleep(10)
    else: raise ValueError("Published source or metadata differs")
    for route,sha in json.loads(manifest)["files"].items():
        if hashlib.sha256(fetch(urllib.parse.quote(route,safe="/"))).hexdigest()!=sha:
            raise ValueError("Published website content differs: "+route)
    platforms=normalize(expected)
    repo=os.environ["GITHUB_REPOSITORY"]
    plan=json.loads((directory/"publication-plan.json").read_text())
    names={"android":"SwipeMyMedia-android.apk","ios":"SwipeMyMedia-ios.ipa"}
    for platform in ("android","ios"):
        row=platforms[platform]
        data=json.loads(subprocess.check_output(["gh","api",f"repos/{repo}/releases/tags/{row['tag']}"],text=True))
        asset=next((a for a in data["assets"] if a["name"]==names[platform] and a["size"]==row["bytes"] and a["browser_download_url"]==row["downloadURL"]),None)
        if data["draft"] or data["prerelease"] or not asset:
            raise ValueError("Expected a stable public release")
        download_binary=needs_binary_verification(platform,set(plan["publish"]),asset,row)
        dest=Path("verified-"+platform);dest.mkdir()
        patterns=["--pattern","SHA256SUMS.txt"]+(["--pattern",names[platform]] if download_binary else [])
        subprocess.run(["gh","release","download",row["tag"],"--repo",repo,"--dir",str(dest),*patterns],check=True)
        if (download_binary and digest(dest/names[platform])!=row["sha256"]) or f'{row["sha256"]}  {names[platform]}' not in (dest/"SHA256SUMS.txt").read_text().splitlines():
            raise ValueError("Published checksum mismatch")
    latest=json.loads(subprocess.check_output(["gh","api",f"repos/{repo}/releases/latest"],text=True))
    if latest["tag_name"]!=platforms["android"]["tag"] or not any(a["name"]==names["android"] for a in latest["assets"]):
        raise ValueError("Latest APK install route is broken")
    latest_ios=json.loads(source)["apps"][0]["versions"][0]
    if latest_ios["downloadURL"]!=platforms["ios"]["downloadURL"] or latest_ios["size"]!=platforms["ios"]["bytes"]:
        raise ValueError("Latest iOS installer source differs")
if __name__=="__main__":main()
