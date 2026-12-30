"""Promote only an explicitly selected, successfully verified set from an identical master tree."""
import json
import os
import shutil
import subprocess
import urllib.request
import zipfile
import plistlib
from pathlib import Path
from generate_release_metadata import BASE, digest, generate, normalize

REPO=os.environ.get("GITHUB_REPOSITORY","")
NAMES={"android":"SwipeMyMedia-android.apk","ios":"SwipeMyMedia-ios.ipa"}
def gh(*args):
    return subprocess.check_output(["gh",*args,"--repo",REPO],text=True)
def api(path):
    return json.loads(subprocess.check_output(["gh","api",f"repos/{REPO}/{path}"],text=True))
def git(*args):
    return subprocess.check_output(["git",*args],text=True).strip()
def fetch(name,destination):
    with urllib.request.urlopen(BASE+name,timeout=30) as response:
        destination.write_bytes(response.read())

def required_jobs(plan,sha,attempts):
    """Reuse successful jobs only when the exact job, SHA and attempt are known."""
    latest={}
    for attempt,jobs in sorted(attempts.items()):
        for job in jobs:
            name=job["name"]
            if job.get("head_sha")!=sha:
                raise ValueError("Mixed job revision")
            # An omitted prior successful job is retained; an explicit skipped or
            # failed execution of a required job does not authorize promotion.
            latest[name]=(attempt,job)
    for name in set(["plan","shared",*plan["checks"]]):
        attempt,job=latest.get(name,(0,{}))
        if job.get("conclusion")!="success":
            raise ValueError("Required job not successfully verified: "+name)
    if plan["run_attempt"]!=latest["plan"][0]:
        raise ValueError("Plan artifact attempt mismatch")
    return latest

def check_artifact_provenance(root,platform,sha,tree,attempt):
    for kind,expected in (("sha",sha),("tree",tree)):
        if (root/f"{platform}-{kind}.txt").read_text().strip()!=expected:
            raise ValueError("Artifact revision mismatch: "+kind)
    if int((root/f"{platform}-attempt.txt").read_text())!=attempt:
        raise ValueError("Artifact job attempt mismatch")

def main():
    run_id=os.environ["RUN_ID"]
    if not run_id.isdecimal(): raise ValueError("Invalid run ID")
    run=api("actions/runs/"+run_id)
    if run["conclusion"]!="success" or run["path"]!=".github/workflows/ci.yml" or run["head_repository"]["full_name"]!=REPO or not run["head_branch"].startswith("verify/"):
        raise ValueError("Untrusted or unsuccessful verification")
    sha=run["head_sha"]
    git("fetch","origin",sha)
    tree=git("rev-parse","HEAD^{tree}")
    if tree!=git("rev-parse",sha+"^{tree}"): raise ValueError("Verified source tree differs from master")
    gh("run","download",run_id,"-n","verification-plan","-D","promotion-plan")
    plan=json.loads(Path("promotion-plan/verification-plan.json").read_text())
    if plan["run_id"]!=run_id or plan["sha"]!=sha or plan["tree"]!=tree:
        raise ValueError("Invalid plan provenance")
    intent=json.loads(Path("release-intent.json").read_text())
    if sorted(intent["publish"])!=plan["publish"] or intent.get("tag")!=plan["tag"] or intent["base"]!=plan["base"]:
        raise ValueError("Publication intent differs")
    if not plan["publish"] or os.environ.get("PROMOTE_SCOPE")!=",".join(plan["publish"]):
        raise ValueError("Explicit promotion scope must match the verified intent")
    attempts={}
    for attempt in range(1,int(run["run_attempt"])+1):
        page=1;attempts[attempt]=[]
        while True:
            batch=api(f"actions/runs/{run_id}/attempts/{attempt}/jobs?per_page=100&page={page}")["jobs"]
            attempts[attempt]+=batch
            if len(batch)<100: break
            page+=1
    latest=required_jobs(plan,sha,attempts)
    artifacts=Path("artifacts");artifacts.mkdir()
    native=sorted(set(plan["publish"]) & NAMES.keys())
    for platform in native:
        out=Path(platform+"-verified")
        gh("run","download",run_id,"-n",platform+"-verified","-D",str(out))
        check_artifact_provenance(out,platform,sha,tree,latest[platform][0])
        package=out/NAMES[platform]
        if digest(package)!=(out/f"{platform}-hash.txt").read_text().strip(): raise ValueError("Artifact digest mismatch")
        if platform=="android":
            version,build=plan["versions"][platform]
            if (out/"android-version.txt").read_text().strip()!=version or int((out/"android-build.txt").read_text())!=build:
                raise ValueError("Android package provenance mismatch")
            shutil.copyfile(out/"android-build.txt",artifacts/"android-build.txt")
        shutil.copyfile(package,artifacts/package.name)

    prior_source=Path("prior-source.json")
    prior_release=Path("prior-release.json")
    fetch("source.json",prior_source)
    fetch("release.json",prior_release)
    existing=normalize(json.loads(prior_release.read_text()))
    tag=plan["tag"]
    if native:
        for platform in native:
            new=tuple(map(int,tag[1:].split(".")))
            old=tuple(map(int,existing[platform]["version"].split(".")))
            if new<old: raise ValueError("Refusing downgrade of published component")
        generate(tag,artifacts,Path("pages"),prior_source,prior_release,native)
    else:
        shutil.copyfile(prior_source,Path("pages/source.json"))
        shutil.copyfile(prior_release,Path("pages/release.json"))
    if "ios" in native:
        with zipfile.ZipFile(artifacts/NAMES["ios"]) as archive:
            roots=[n for n in archive.namelist() if n.startswith("Payload/") and n.endswith("/Info.plist") and n.count("/")==2]
            if len(roots)!=1: raise ValueError("Invalid IPA")
            info=plistlib.loads(archive.read(roots[0]))
            version,build=plan["versions"]["ios"]
            if info["CFBundleShortVersionString"]!=version or str(info["CFBundleVersion"])!=str(build):
                raise ValueError("iOS package provenance mismatch")
    if "website" not in plan["publish"]:
        for path in Path("pages").rglob("*"):
            if path.is_file() and path.name not in ("source.json","release.json"):
                fetch(path.relative_to("pages").as_posix(),path)

    # Validate untouched platform metadata before a new release is exposed.
    for platform, row in existing.items():
        release=api("releases/tags/"+row["tag"])
        if release["draft"] or release["prerelease"]:
            raise ValueError("Previous platform release is not stable")
        asset=next((a for a in release["assets"] if a["name"]==NAMES[platform]),None)
        if not asset or asset["size"]!=row["bytes"]:
            raise ValueError("Previous platform asset mismatch")
        if asset.get("digest") and asset["digest"]!="sha256:"+row["sha256"]:
            raise ValueError("Previous platform asset digest mismatch")
        checks=Path("prior-"+platform);checks.mkdir()
        gh("release","download",row["tag"],"--dir",str(checks),"--pattern","SHA256SUMS.txt")
        if f'{row["sha256"]}  {NAMES[platform]}' not in (checks/"SHA256SUMS.txt").read_text().splitlines():
            raise ValueError("Previous platform checksum mismatch")
    if native:
        tag_ref="refs/tags/"+tag
        remote=git("ls-remote","--tags","origin",tag_ref)
        if remote:
            git("fetch","origin",tag_ref)
            if git("rev-parse","FETCH_HEAD^{tree}")!=tree:raise ValueError("Tag points at a different source tree")
        expected={NAMES[p] for p in native}|{"SHA256SUMS.txt"}
        releases=[];page=1
        while True:
            batch=api(f"releases?per_page=100&page={page}");releases+=batch
            if len(batch)<100:break
            page+=1
        prior=next((r for r in releases if r["tag_name"]==tag),None)
        if prior:
            present={a["name"] for a in prior["assets"]}
            if prior["prerelease"] or not present<=expected or not prior["draft"] and present!=expected:
                raise ValueError("Published scope differs; refusing replacement")
            target=Path("existing");target.mkdir()
            for name in sorted(present):
                gh("release","download",tag,"--dir",str(target),"--pattern",name)
                if digest(target/name)!=digest(artifacts/name): raise ValueError("Published asset differs; refusing replacement")
            if prior["draft"]:
                if prior["target_commitish"]!=os.environ["GITHUB_SHA"] and not remote:
                    raise ValueError("Draft targets a different commit")
                for name in sorted(expected-present):
                    gh("release","upload",tag,str(artifacts/name))
                gh("release","edit",tag,"--draft=false","--latest="+("true" if "android" in native else "false"))
        else:
            gh("release","create",tag,"--draft","--target",os.environ["GITHUB_SHA"],"--title","Swipe My Media "+tag,"--notes","Verified "+", ".join(native)+" release",*[str(artifacts/name) for name in sorted(expected)])
            gh("release","edit",tag,"--draft=false","--latest="+("true" if "android" in native else "false"))
    Path("publication-plan.json").write_text(json.dumps(plan))
    with open(os.environ["GITHUB_OUTPUT"],"a") as out:
        out.write("verified_sha="+sha+"\n")
        out.write("verified_branch="+run["head_branch"]+"\n")

if __name__=="__main__":main()
