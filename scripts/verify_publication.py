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
from release_tags import publication_tags

def fetch(name):
    with urllib.request.urlopen(BASE+name,timeout=30) as response:
        return response.read()

def needs_binary_verification(platform,selected,asset,row):
    published_digest=asset.get("digest")
    if published_digest and published_digest!="sha256:"+row["sha256"]:
        raise ValueError("Published checksum mismatch")
    return platform in selected or not published_digest

def verify_checksum_manifest(platform,row,asset_name,contents):
    expected=f'{row["sha256"]}  {asset_name}'
    lines=contents.splitlines()
    if expected not in lines or (row["tag"].startswith(platform+"-") and lines!=[expected]):
        raise ValueError("Published checksum mismatch")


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
    tags=publication_tags(plan)
    names={"android":"SwipeMyMedia-android.apk","ios":"SwipeMyMedia-ios.ipa"}
    for platform in ("android","ios"):
        row=platforms[platform]
        if platform in tags and row["tag"]!=tags[platform]:
            raise ValueError("Published tag differs from verified publication intent")
        data=json.loads(subprocess.check_output(["gh","api",f"repos/{repo}/releases/tags/{row['tag']}"],text=True))
        if row["tag"].startswith(platform+"-") and {a["name"] for a in data["assets"]}!={names[platform],"SHA256SUMS.txt"}:
            raise ValueError("Platform release asset scope differs")
        asset=next((a for a in data["assets"] if a["name"]==names[platform] and a["size"]==row["bytes"] and a["browser_download_url"]==row["downloadURL"]),None)
        if data["draft"] or data["prerelease"] or not asset:
            raise ValueError("Expected a stable public release")
        download_binary=needs_binary_verification(platform,set(plan["publish"]),asset,row)
        dest=Path("verified-"+platform);dest.mkdir()
        patterns=["--pattern","SHA256SUMS.txt"]+(["--pattern",names[platform]] if download_binary else [])
        subprocess.run(["gh","release","download",row["tag"],"--repo",repo,"--dir",str(dest),*patterns],check=True)
        if download_binary and digest(dest/names[platform])!=row["sha256"]:
            raise ValueError("Published checksum mismatch")
        verify_checksum_manifest(platform,row,names[platform],(dest/"SHA256SUMS.txt").read_text())
    latest=json.loads(subprocess.check_output(["gh","api",f"repos/{repo}/releases/latest"],text=True))
    if latest["tag_name"]!=platforms["android"]["tag"] or not any(a["name"]==names["android"] for a in latest["assets"]):
        raise ValueError("Latest APK install route is broken")
    latest_ios=json.loads(source)["apps"][0]["versions"][0]
    if (latest_ios["downloadURL"]!=platforms["ios"]["downloadURL"] or latest_ios["size"]!=platforms["ios"]["bytes"]
        or latest_ios["version"]!=platforms["ios"]["version"]
        or (platforms["ios"].get("buildVersion") is not None and str(latest_ios["buildVersion"])!=str(platforms["ios"]["buildVersion"]))):
        raise ValueError("Latest iOS installer source differs")
if __name__=="__main__":main()
