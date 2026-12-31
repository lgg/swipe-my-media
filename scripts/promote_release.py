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
from verification_provenance import collect_verified, required_jobs, native_artifact
from component_inputs import COMPONENTS, fingerprints_at, affected
from release_plan import resolve, version_at
from release_tags import publication_tags, release_groups
from release_scope import recovery_source, read_json_at, changed_paths, require_scope
from site_publication import preserve_website, write_manifest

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

def check_artifact_provenance(root,platform,sha,tree,attempt):
    for kind,expected in (("sha",sha),("tree",tree)):
        if (root/f"{platform}-{kind}.txt").read_text().strip()!=expected:
            raise ValueError("Artifact revision mismatch: "+kind)
    if int((root/f"{platform}-attempt.txt").read_text())!=attempt:
        raise ValueError("Artifact job attempt mismatch")

def verify_existing_assets(prior,expected,artifacts,target,download):
    present={a["name"] for a in prior["assets"]}
    if prior["prerelease"] or not present<=expected or not prior["draft"] and present!=expected:
        raise ValueError("Published scope differs; refusing replacement")
    target.mkdir(parents=True)
    for name in sorted(present):
        download(name,target)
        if digest(target/name)!=digest(artifacts/name):raise ValueError("Published asset differs; refusing replacement")
    return present

def validate_component_update(old,new):
    before=tuple(map(int,old["version"].split(".")))
    after=tuple(map(int,new["version"].split(".")))
    if after<before:
        raise ValueError("Refusing downgrade of published component")
    if after==before:
        # Retry the exact immutable release, never publish the same version under a new alias.
        if (any(old.get(k)!=new.get(k) for k in ("tag","downloadURL","sha256","bytes"))
            or (old.get("buildVersion") is not None and str(old["buildVersion"])!=str(new.get("buildVersion")))):
            raise ValueError("Published version differs; refusing replacement")
    elif old.get("buildVersion") is not None and (new.get("buildVersion") is None or int(new["buildVersion"])<=int(old["buildVersion"])):
        raise ValueError("Published build must advance")


def promote_releases(tags,artifacts,source,tree):
    """Preflight every tag, then complete every draft before publishing any.

    GitHub does not offer cross-release atomic edits. A partial failure is safe
    to retry: existing public releases must be identical and are never replaced.
    Only the APK-bearing release is marked latest, even when iOS publishes later.
    """
    groups=release_groups(tags)
    releases=[];page=1
    while True:
        batch=api(f"releases?per_page=100&page={page}");releases+=batch
        if len(batch)<100:break
        page+=1
    pending=[]
    for tag,platforms in groups.items():
        tag_ref="refs/tags/"+tag
        remote=git("ls-remote","--tags","origin",tag_ref)
        if remote:
            git("fetch","origin",tag_ref)
            if git("rev-parse","FETCH_HEAD^{tree}")!=tree:raise ValueError("Tag points at a different source tree")
        expected={NAMES[p] for p in platforms}|{"SHA256SUMS.txt"}
        # The checksum file is release-specific; never upload the combined native hash list.
        stage=artifacts/"release-assets"/tag
        stage.mkdir(parents=True)
        for platform in platforms:
            shutil.copyfile(artifacts/NAMES[platform],stage/NAMES[platform])
        shutil.copyfile(artifacts/"checksums"/tag/"SHA256SUMS.txt",stage/"SHA256SUMS.txt")
        prior=next((r for r in releases if r["tag_name"]==tag),None)
        if prior:
            present=verify_existing_assets(prior,expected,stage,artifacts/"existing"/tag,
                lambda name,target:gh("release","download",tag,"--dir",str(target),"--pattern",name))
            if not prior["draft"]:
                if not remote:raise ValueError("Published release has no tag")
                continue
            if prior["target_commitish"]!=source and not remote:
                raise ValueError("Draft targets a different commit")
        else:
            present=set()
        pending.append((tag,platforms,stage,expected,present,prior))
    for tag,platforms,stage,expected,present,prior in pending:
        if prior:
            for name in sorted(expected-present):
                gh("release","upload",tag,str(stage/name))
        else:
            gh("release","create",tag,"--draft","--target",source,"--title","Swipe My Media "+tag,
                "--notes","Verified "+", ".join(platforms)+" release",*[str(stage/name) for name in sorted(expected)])
    # Publish iOS first and Android last. The APK-bearing release stays GitHub latest.
    for tag,platforms,*_ in sorted(pending,key=lambda item:"android" in item[1]):
        gh("release","edit",tag,"--draft=false","--latest="+("true" if "android" in platforms else "false"))


def main():
    run_id=os.environ["RUN_ID"]
    if not run_id.isdecimal(): raise ValueError("Invalid run ID")
    run=api("actions/runs/"+run_id)
    if run["conclusion"]!="success" or run["path"]!=".github/workflows/ci.yml" or run["head_repository"]["full_name"]!=REPO or not run["head_branch"].startswith("verify/"):
        raise ValueError("Untrusted or unsuccessful verification")
    sha=run["head_sha"]
    git("fetch","origin",sha)
    head=git("rev-parse","HEAD")
    source=os.environ.get("PROMOTION_SOURCE_SHA") or head
    if source!=head:
        requested=os.environ["PROMOTE_SCOPE"].split(",")
        if recovery_source(head,run_id,requested)!=source:raise ValueError("Invalid recovered source")
    tree=git("rev-parse",source+"^{tree}")
    if tree!=git("rev-parse",sha+"^{tree}"): raise ValueError("Verified source tree differs from master")
    plan,provenance=collect_verified(run_id,sha,tree)
    intent=read_json_at(source,"release-intent.json")
    require_scope(intent,changed_paths(intent["base"],source))
    if sorted(intent["publish"])!=plan["publish"] or publication_tags(intent)!=publication_tags(plan) or intent["base"]!=plan["base"]:
        raise ValueError("Publication intent differs")
    if not plan["publish"] or os.environ.get("PROMOTE_SCOPE")!=",".join(plan["publish"]):
        raise ValueError("Explicit promotion scope must match the verified intent")
    before={p:version_at(plan["base"],p) for p in NAMES}
    after={p:version_at(sha,p) for p in NAMES}
    publish,_=resolve(intent,[],before,after)
    changed=affected(fingerprints_at(plan["base"]),fingerprints_at(sha))
    required=set(publish)|(changed&COMPONENTS)
    if publish!=plan["publish"] or not required<=set(plan["checks"]) or {p:list(v) for p,v in after.items()}!=plan["versions"]:
        raise ValueError("Verified checks or versions differ from actual inputs")
    if (required or "shared" in changed) and not plan["shared_required"]:
        raise ValueError("Required shared verification absent")
    artifacts=Path("artifacts");artifacts.mkdir()
    native=sorted(set(plan["publish"]) & NAMES.keys())
    for platform in native:
        out=Path(platform+"-verified")
        proof=provenance[platform]
        artifact_run=proof["run_id"]
        actual_artifact=native_artifact(artifact_run,platform)
        if any(proof[key]!=value for key,value in actual_artifact.items()):
            raise ValueError("Native artifact identity changed")
        gh("run","download",artifact_run,"-n",platform+"-verified","-D",str(out))
        check_artifact_provenance(out,platform,proof["sha"],proof["tree"],proof["attempt"])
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
    tags=publication_tags(plan)
    if native:
        generate(tags,artifacts,Path("pages"),prior_source,prior_release,native)
        metadata_path=Path("pages/release.json")
        metadata=json.loads(metadata_path.read_text())
        for platform in native:
            validate_component_update(existing[platform],metadata[platform])
            metadata[platform]["provenance"]={**provenance[platform],"verified_sha":sha,"verified_tree":tree}
        metadata_path.write_text(json.dumps(metadata,indent=2)+"\n",encoding="utf-8")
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
        preserve_website(Path("pages"),plan["base"],fetch)
    write_manifest(Path("pages"))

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
        promote_releases(tags,artifacts,source,tree)
    Path("publication-plan.json").write_text(json.dumps({**plan,"artifact_proofs":provenance}))
    with open(os.environ["GITHUB_OUTPUT"],"a") as out:
        out.write("verified_sha="+sha+"\n")
        out.write("verified_branch="+run["head_branch"]+"\n")

if __name__=="__main__":main()
