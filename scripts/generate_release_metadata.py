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

def _platform(tag, key, artifact, build=None):
    data = {"tag":tag, "version":tag[1:], "bytes":artifact.stat().st_size,
            "sha256":digest(artifact), "downloadURL":RELEASE+tag+"/"+artifact.name}
    if build is not None: data["buildVersion"]=str(build)
    return data

def normalize(metadata):
    if "android" in metadata or "ios" in metadata:
        if not {"android","ios"}<=metadata.keys():raise ValueError("Incomplete independent platform metadata")
        result={key:dict(metadata[key]) for key in ("android","ios")}
    else:
        tag=metadata["tag"]
        result={}
        for key,legacy,name in (("android","apk","SwipeMyMedia-android.apk"),("ios","ipa","SwipeMyMedia-ios.ipa")):
            result[key]={"tag":tag,"version":tag[1:],"downloadURL":RELEASE+tag+"/"+name,**metadata[legacy]}
    for key,name in (("android","SwipeMyMedia-android.apk"),("ios","SwipeMyMedia-ios.ipa")):
        row=result[key]; tag=row["tag"]
        if not re.fullmatch(r"v\d+\.\d+\.\d+",tag) or row["version"]!=tag[1:] or row["downloadURL"]!=RELEASE+tag+"/"+name or not isinstance(row["bytes"],int) or row["bytes"]<=0 or not re.fullmatch("[a-f0-9]{64}",row["sha256"]):
            raise ValueError("Invalid previous platform metadata")
    return result

def generate(tag, directory, output, previous=None, previous_release=None, scope=("android","ios")):
    scope=set(scope)
    if not scope <= {"android","ios"} or bool(scope) != bool(tag) or tag and not re.fullmatch(r"v\d+\.\d+\.\d+", tag):
        raise ValueError("Invalid scope or stable tag")
    apk=directory/"SwipeMyMedia-android.apk"
    ipa=directory/"SwipeMyMedia-ios.ipa"
    selected=[(key,path) for key,path in (("android",apk),("ios",ipa)) if key in scope]
    for key,path in (("android",apk),("ios",ipa)):
        if key in scope and (not path.is_file() or not path.stat().st_size):
            raise ValueError("Missing selected artifact")
        if key not in scope and path.exists(): raise ValueError("Unexpected unselected artifact")
    if scope!={"android","ios"} and (not previous or not previous.is_file() or not previous_release or not previous_release.is_file()):
        raise ValueError("Previous verified platform metadata required")
    old_source=json.loads(previous.read_text(encoding="utf-8")) if previous and previous.is_file() else None
    old_metadata=normalize(json.loads(previous_release.read_text(encoding="utf-8"))) if previous_release and previous_release.is_file() else {}
    if old_source:
        if old_source["identifier"]!=BUNDLE+".source" or len(old_source["apps"])!=1 or old_source["apps"][0]["bundleIdentifier"]!=BUNDLE:
            raise ValueError("Unexpected source identity")
        if old_metadata and old_source["apps"][0]["versions"][0]["downloadURL"]!=old_metadata["ios"]["downloadURL"]:
            raise ValueError("Previous source and release metadata list different IPA")
    output.mkdir(parents=True,exist_ok=True)
    if "android" in scope:
        old_metadata["android"]=_platform(tag,"android",apk,(directory/"android-build.txt").read_text().strip() if (directory/"android-build.txt").is_file() else None)
    if "ios" not in scope:
        shutil.copyfile(previous,output/"source.json")
        if not scope: shutil.copyfile(previous_release,output/"release.json")
        else: (output/"release.json").write_text(json.dumps(old_metadata,indent=2)+"\n",encoding="utf-8")
        if selected: (directory/"SHA256SUMS.txt").write_text("".join(f"{digest(path)}  {path.name}\n" for _,path in selected),encoding="utf-8")
        return old_source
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
    if old_source:
        source = old_source
        for old in source.get("apps", []):
            if old.get("bundleIdentifier") == BUNDLE:
                existing=next((v for v in old.get("versions",[]) if v["version"]==tag[1:]),None)
                if existing:
                    if any(existing.get(k)!=version.get(k) for k in ("downloadURL","size","buildVersion")): raise ValueError("Existing source version differs")
                    app["versions"][0]=existing
                if not existing and int(version["buildVersion"])<=int(old["versions"][0]["buildVersion"]):raise ValueError("iOS build must advance")
                app["versions"] += [v for v in old.get("versions", []) if v["version"] != tag[1:]]
                app={**old,**app}
    source = {"name": "Swipe My Media", "identifier": BUNDLE + ".source",
        "subtitle": SOURCE_DESCRIPTION, "description": SOURCE_DESCRIPTION,
        "iconURL": BASE + "app-icon.png", "website": BASE, "tintColor": "#26B96A",
        "apps": [app], "news": []}
    if old_source:source={**source,**old_source,"apps":[app]}
    output.mkdir(parents=True, exist_ok=True)
    (output / "source.json").write_text(json.dumps(source, indent=2) + "\n", encoding="utf-8")
    old_metadata["ios"]=_platform(tag,"ios",ipa,info["CFBundleVersion"])
    (output / "release.json").write_text(json.dumps(old_metadata,indent=2)+"\n",encoding="utf-8")
    (directory / "SHA256SUMS.txt").write_text("".join(f"{digest(path)}  {path.name}\n" for _,path in selected), encoding="utf-8")
    return source

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--tag", required=True)
    parser.add_argument("--artifacts",type=Path,required=True)
    parser.add_argument("--output",type=Path,required=True)
    parser.add_argument("--previous",type=Path)
    parser.add_argument("--previous-release",type=Path)
    parser.add_argument("--scope",default="android,ios")
    args = parser.parse_args()
    generate(args.tag or None,args.artifacts,args.output,args.previous,args.previous_release,args.scope.split(",") if args.scope else [])
