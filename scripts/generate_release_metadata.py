"""Generate Pages metadata from real verified release artifacts."""
import argparse
import hashlib
import json
import plistlib
import re
import shutil
import zipfile
from datetime import datetime, timezone
from pathlib import Path

BASE = "https://lgg.github.io/swipe-my-media/"
RELEASE = "https://github.com/lgg/swipe-my-media/releases/download/"
BUNDLE = "io.github.lgg.swipemymedia"
SOURCE_DESCRIPTION = "Sort photos and videos with a swipe"

def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()

def generate(tag, directory, output, previous=None):
    if not re.fullmatch(r"v\d+\.\d+\.\d+", tag):
        raise ValueError("A stable semantic version tag is required")
    apk = directory / "SwipeMyMedia-android.apk"
    ipa = directory / "SwipeMyMedia-ios.ipa"
    if not apk.is_file() or not ipa.is_file() or not apk.stat().st_size or not ipa.stat().st_size:
        raise ValueError("Both non-empty verified release artifacts are required")
    with zipfile.ZipFile(ipa) as archive:
        paths = [name for name in archive.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist",name)]
        if len(paths) != 1:
            raise ValueError("IPA must contain exactly one top-level application")
        info = plistlib.loads(archive.read(paths[0]))
    if info["CFBundleIdentifier"] != BUNDLE or info["CFBundleShortVersionString"] != tag[1:]:
        raise ValueError("IPA identity or version mismatch")
    version = {
        "version": tag[1:], "buildVersion": str(info["CFBundleVersion"]),
        "date": datetime.now(timezone.utc).isoformat(),
        "downloadURL": RELEASE + tag + "/" + ipa.name,
        "size": ipa.stat().st_size, "minOSVersion": info["MinimumOSVersion"],
    }
    app = {
        "name": "Swipe My Media", "bundleIdentifier": BUNDLE, "developerName": "LGG",
        "subtitle": "Organize your media library with a swipe",
        "localizedDescription": "Free, native media organization with a review queue and local processing.",
        "iconURL": BASE + "app-icon.png", "tintColor": "#26B96A", "category": "photo-video",
        "versions": [version], "appPermissions": {"entitlements": [], "privacy": [{"name": "NSPhotoLibraryUsageDescription", "usageDescription": info.get("NSPhotoLibraryUsageDescription", "Organize photos and videos you grant access to.")},{"name":"NSPhotoLibraryAddUsageDescription","usageDescription":info.get("NSPhotoLibraryAddUsageDescription","Save the story image you choose to export.")}]},
    }
    if previous and previous.is_file():
        source = json.loads(previous.read_text(encoding="utf-8"))
        for old in source.get("apps", []):
            if old.get("bundleIdentifier") == BUNDLE:
                app["versions"] += [v for v in old.get("versions", []) if v["version"] != tag[1:]]
    source = {"name": "Swipe My Media", "identifier": BUNDLE + ".source",
        "subtitle": SOURCE_DESCRIPTION, "description": SOURCE_DESCRIPTION,
        "iconURL": BASE + "app-icon.png", "website": BASE, "tintColor": "#26B96A",
        "apps": [app], "news": []}
    output.mkdir(parents=True, exist_ok=True)
    (output / "source.json").write_text(json.dumps(source, indent=2) + "\n", encoding="utf-8")
    (output / "release.json").write_text(json.dumps({"tag": tag, "apk": {"bytes": apk.stat().st_size, "sha256": digest(apk)}, "ipa": {"bytes": ipa.stat().st_size, "sha256": digest(ipa)}}, indent=2)+"\n", encoding="utf-8")
    (directory / "SHA256SUMS.txt").write_text("".join(f"{digest(path)}  {path.name}\n" for path in (apk,ipa)), encoding="utf-8")
    return source

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--tag", required=True)
    parser.add_argument("--artifacts",type=Path,required=True)
    parser.add_argument("--output",type=Path,required=True)
    parser.add_argument("--previous",type=Path)
    args = parser.parse_args()
    generate(args.tag,args.artifacts,args.output,args.previous)
