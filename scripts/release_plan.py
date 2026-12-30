"""Validate explicit publication intent and derive verification impact from the exact source tree."""
import json
import os
import re
import subprocess
from pathlib import Path
from urllib.parse import quote
from verification_provenance import paged, trusted_run, load_plan, expansion, attempts_for, latest_jobs, select_reuse
from component_inputs import JOBS, fingerprints_at, affected, path_jobs
from release_scope import changed_paths, require_scope

COMPONENTS = {"android", "ios", "website"}
VERSION = re.compile(r"v(\d+)\.(\d+)\.(\d+)")

def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()

def version_at(ref, platform):
    path = "android/app/build.gradle.kts" if platform == "android" else "ios/project.yml"
    content = git("show", f"{ref}:{path}")
    if platform == "android":
        return re.search(r'versionName = "([^"]+)"', content)[1], int(re.search(r"versionCode = (\d+)", content)[1])
    return re.search(r"MARKETING_VERSION: ([\d.]+)", content)[1], int(re.search(r"CURRENT_PROJECT_VERSION: (\d+)", content)[1])

def checks_for(paths, publish):
    required=set(publish)
    for path in paths:required.update(path_jobs(path)&COMPONENTS)
    return required

def resolve(intent, paths, before, after):
    requested = intent["publish"]
    publish = set(requested)
    if len(requested) != len(publish) or not publish <= COMPONENTS:
        raise ValueError("Invalid publication component scope")
    tag = intent.get("tag")
    native = publish & {"android", "ios"}
    if bool(native) != bool(tag) or tag and not VERSION.fullmatch(tag):
        raise ValueError("A stable tag is required only for a native publication")
    for platform in ("android", "ios"):
        old_v, old_b = before[platform]
        new_v, new_b = after[platform]
        if platform in native:
            if "v"+new_v != tag or tuple(map(int,new_v.split("."))) <= tuple(map(int,old_v.split("."))) or new_b <= old_b:
                raise ValueError(f"{platform}: release version/build must advance and match tag")
        elif (old_v,old_b)!=(new_v,new_b):
            raise ValueError(f"{platform}: unselected platform version/build must be unchanged")
    return sorted(publish), sorted(checks_for(paths, publish))

def plan():
    intent = json.loads(Path("release-intent.json").read_text())
    base = intent["base"]
    sha = git("rev-parse","HEAD")
    if not re.fullmatch(r"[a-f0-9]{40}",base) or subprocess.run(["git","merge-base","--is-ancestor",base,sha]).returncode:
        raise ValueError("Intent base must be an ancestor of the verified source")
    if base != git("merge-base","origin/master",sha):
        raise ValueError("Intent base differs from actual master merge base")
    before = {p: version_at(base,p) for p in ("android","ios")}
    after = {p: version_at(sha,p) for p in ("android","ios")}
    publish,_=resolve(intent,[],before,after)
    require_scope(intent,changed_paths(base,sha))
    current=fingerprints_at(sha)
    changed=affected(fingerprints_at(base),current)
    checks=sorted(set(publish)|(changed&COMPONENTS))
    return dict(schema=2,publish=publish,checks=checks,shared_required=bool(checks or "shared" in changed),
                fingerprints=current,tag=intent.get("tag"),base=base,sha=sha,tree=git("rev-parse","HEAD^{tree}"),
                versions={p:list(v) for p,v in after.items()},run_id=os.environ.get("GITHUB_RUN_ID"),run_attempt=int(os.environ.get("GITHUB_RUN_ATTEMPT","1")))

def schedule(result):
    run_id=result["run_id"]
    ref=os.environ.get("GITHUB_REF","")
    if not run_id or not run_id.isdecimal() or not ref.startswith("refs/heads/verify/"):
        raise ValueError("Only audited verify/ revisions may run")
    branch=ref.removeprefix("refs/heads/")
    prior=os.environ.get("PRIOR_RUN_ID","")
    requested=os.environ.get("ADDITIONAL_CHECKS","")
    same=sorted((r for r in paged(f"actions/workflows/ci.yml/runs?head_sha={result['sha']}","workflow_runs")
                 if int(r["id"])<int(run_id) and trusted_run(r,result["sha"])),key=lambda r:r["id"])
    if same:
        successful=[r for r in same if r["conclusion"]=="success"]
        if not prior.isdecimal() or not requested or not successful or str(successful[-1]["id"])!=prior:
            raise ValueError("Verification exists; retry failed jobs or extend the latest successful exact-SHA run")
        for r in same:
            if int(r["id"])>int(prior) and (r["status"]!="completed" or
                latest_jobs(attempts_for(str(r["id"]),r),result["sha"]).get("plan",(0,{}))[1].get("conclusion")=="success"):
                raise ValueError("An extension already exists; retry its failed jobs")
        run,previous,_=load_plan(prior)
        if run["head_branch"]!=branch:raise ValueError("Extension must use the same verified branch")
        result["checks"],_=expansion(result,previous,set(requested.split(",")))
        result["shared_required"]=True
    elif prior or requested:raise ValueError("No previous verification to expand")
    required=set(result["checks"])|({"shared"} if result["shared_required"] else set())
    history=list(paged("actions/workflows/ci.yml/runs?branch="+quote(branch,safe=""),"workflow_runs"))
    result["reuse"]=select_reuse(result,branch,history,required)
    result["execute"]=sorted(required-result["reuse"].keys())
    print(json.dumps({"execute":result["execute"],"reused":result["reuse"]},indent=2))
    return result

if __name__ == "__main__":
    result=schedule(plan())
    Path("verification-plan.json").write_text(json.dumps(result,indent=2)+"\n")
    with open(os.environ["GITHUB_OUTPUT"],"a") as out:
        for component in JOBS:
            out.write(f"{component}={'true' if component in result['execute'] else 'false'}\n")
