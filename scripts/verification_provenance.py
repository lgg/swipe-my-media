"""Content-addressed CI provenance, job retries and cross-revision reuse."""
import json
import os
import re
import subprocess
import tempfile
from functools import lru_cache
from pathlib import Path
from component_inputs import COMPONENTS,JOBS,fingerprints_at
from release_tags import publication_tags

REPO=os.environ.get("GITHUB_REPOSITORY","")
def api(path):
    return json.loads(subprocess.check_output(["gh","api",f"repos/{REPO}/{path}"],text=True))

def paged(path,key):
    page=1
    while True:
        batch=api(path+("&" if "?" in path else "?")+f"per_page=100&page={page}")[key]
        yield from batch
        if len(batch)<100:return
        page+=1

def git(*args):
    return subprocess.check_output(["git",*args],text=True).strip()

def trusted_run(run,sha):
    return (re.fullmatch(r"[a-f0-9]{40}",sha or "") is not None
            and run.get("head_sha")==sha and run.get("path")==".github/workflows/ci.yml"
            and (run.get("head_repository") or {}).get("full_name")==REPO
            and run.get("head_branch","").startswith("verify/"))

def attempts_for(run_id,run):
    return {i:list(paged(f"actions/runs/{run_id}/attempts/{i}/jobs","jobs"))
            for i in range(1,int(run["run_attempt"])+1)}

def latest_jobs(attempts,sha):
    latest={}
    for attempt,jobs in sorted(attempts.items()):
        for job in jobs:
            if job.get("head_sha")!=sha:raise ValueError("Mixed job revision")
            latest[job["name"]]=(attempt,job)
    return latest

def required_jobs(plan,sha,attempts):
    latest=latest_jobs(attempts,sha)
    for name in {"plan",*plan.get("execute",["shared",*plan["checks"]])}:
        if latest.get(name,(0,{}))[1].get("conclusion")!="success":
            raise ValueError("Required job not successfully verified: "+name)
    if plan["run_attempt"]!=latest["plan"][0]:raise ValueError("Plan artifact attempt mismatch")
    return latest

def invariant(plan):
    return {**{k:plan[k] for k in ("sha","tree","base","publish","versions")}, "tags":publication_tags(plan)}

def expansion(current,previous,extra):
    if invariant(current)!=invariant(previous):raise ValueError("Cannot expand different tree/intent")
    old=set(previous["checks"]);required=set(current["checks"])
    if not extra or not extra<=COMPONENTS-old or not required<=old|extra:
        raise ValueError("Expansion must select only newly required checks")
    return sorted(old|extra),sorted(extra)

@lru_cache(maxsize=64)
def run_details(run_id):
    run=api("actions/runs/"+str(run_id))
    sha=run.get("head_sha")
    if not trusted_run(run,sha):raise ValueError("Untrusted verification run")
    return run,latest_jobs(attempts_for(str(run_id),run),sha)

@lru_cache(maxsize=64)
def load_plan(run_id):
    run,jobs=run_details(str(run_id))
    sha=run["head_sha"]
    if jobs.get("plan",(0,{}))[1].get("conclusion")!="success":raise ValueError("No successful plan")
    if len([a for a in paged(f"actions/runs/{run_id}/artifacts","artifacts")
            if a["name"]=="verification-plan" and not a.get("expired")])!=1:
        raise ValueError("Verification plan artifact unavailable")
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(["gh","run","download",str(run_id),"-n","verification-plan","-D",tmp,"--repo",REPO],check=True)
        plan=json.loads((Path(tmp)/"verification-plan.json").read_text())
    if (str(plan["run_id"]),plan["sha"],plan["tree"],plan["run_attempt"])!=(str(run_id),sha,git("rev-parse",sha+"^{tree}"),jobs["plan"][0]):
        raise ValueError("Invalid plan provenance")
    intent=json.loads(git("show",f"{sha}:release-intent.json"))
    if (plan["base"],plan["publish"],publication_tags(plan))!=(intent["base"],sorted(intent["publish"]),publication_tags(intent)):
        raise ValueError("Prior plan differs from source release intent")
    if not set(plan["checks"])<=COMPONENTS or not set(plan.get("execute",["shared",*plan["checks"]]))<=JOBS:
        raise ValueError("Invalid verification scope")
    if "fingerprints" in plan and plan["fingerprints"]!=fingerprints_at(sha):
        raise ValueError("Plan input fingerprints differ from source")
    return run,plan,jobs

@lru_cache(maxsize=64)
def native_artifact(run_id,name):
    matches=[a for a in paged(f"actions/runs/{run_id}/artifacts","artifacts")
             if a["name"]==name+"-verified" and not a.get("expired")]
    if len(matches)!=1:raise ValueError("Native artifact unavailable or ambiguous: "+name)
    a=matches[0]
    origin=a.get("workflow_run") or {}
    if origin and str(origin.get("id"))!=str(run_id):raise ValueError("Artifact belongs to another run")
    if a.get("digest") and not re.fullmatch(r"sha256:[a-f0-9]{64}",a["digest"]):raise ValueError("Invalid artifact digest")
    return {"artifact_id":a["id"],"artifact_digest":a.get("digest")}

def direct_proof(run_id,name,target,branch):
    """Accept an actually executed successful job, even in a failed parent run.

    Never use a skipped job or a reused/claimed result from an earlier plan
    as direct proof. Source commit must be in this pack's ancestry and the
    component's entire execution input fingerprint must match the target.
    """
    run,prior,jobs=load_plan(str(run_id))
    sha=run["head_sha"]
    if run["head_branch"]!=branch or prior["base"]!=target["base"]:
        raise ValueError("Different verification pack")
    if sha!=target["sha"] and subprocess.run(["git","merge-base","--is-ancestor",sha,target["sha"]],check=False).returncode:
        raise ValueError("Verification is not in target ancestry")
    if int(run_id)>=int(target["run_id"]):raise ValueError("Verification is not earlier than target")
    if name not in prior.get("execute",["shared",*prior["checks"]]) or (name!="shared" and name not in prior["checks"]):
        raise ValueError("Job was not authorized to execute")
    if name in {"android","ios"} and list(prior["versions"][name])!=list(target["versions"][name]):
        raise ValueError("Component version/build differs")
    fingerprint=fingerprints_at(sha)[name]
    if fingerprint!=target["fingerprints"][name]:raise ValueError("Component inputs changed")
    attempt,job=jobs.get(name,(0,{}))
    if job.get("conclusion")!="success":raise ValueError("Job not successful")
    proof={"run_id":str(run_id),"attempt":attempt,"sha":sha,"tree":prior["tree"],"input":fingerprint}
    if name in {"android","ios"}:proof.update(native_artifact(str(run_id),name))
    return proof

def select_reuse(target,branch,candidates,names):
    """Newest compatible direct success per job, not newest whole run."""
    result={}
    for run in sorted(candidates,key=lambda r:int(r["id"]),reverse=True):
        if not trusted_run(run,run.get("head_sha")) or int(run["id"])>=int(target["run_id"]) or run["head_branch"]!=branch:continue
        if run["head_sha"]!=target["sha"] and subprocess.run(["git","merge-base","--is-ancestor",run["head_sha"],target["sha"]],check=False).returncode:continue
        for name in sorted(set(names)-result.keys()):
            try:result[name]=direct_proof(str(run["id"]),name,target,branch)
            except (ValueError,KeyError,TypeError) as error:
                print(f"Cannot reuse {name} from run {run['id']}: {error}")
        if set(result)==set(names):break
    return result

def collect_verified(run_id,sha,tree,visited=None):
    """Revalidate the final exact tree and prove each component independently."""
    run_id=str(run_id)
    if not run_id.isdecimal():raise ValueError("Invalid run")
    run,plan,jobs=load_plan(run_id)
    if not trusted_run(run,sha) or run.get("conclusion")!="success" or plan["tree"]!=tree:
        raise ValueError("Untrusted or unsuccessful final verification")
    if plan.get("schema")!=2:raise ValueError("Final verification must use the component provenance schema")
    required=set(plan["checks"])|({"shared"} if plan["shared_required"] else set())
    execute=set(plan["execute"]);reuse=plan["reuse"]
    if not execute<=required or execute.intersection(reuse) or execute|reuse.keys()!=required:
        raise ValueError("Missing or overlapping component proof")
    proven={}
    for name in execute:
        attempt,job=jobs.get(name,(0,{}))
        if job.get("conclusion")!="success":raise ValueError("Required job not successfully verified: "+name)
        proof={"run_id":run_id,"attempt":attempt,"sha":sha,"tree":tree,"input":plan["fingerprints"][name]}
        if name in {"android","ios"}:proof.update(native_artifact(run_id,name))
        proven[name]=proof
    for name,claimed in reuse.items():
        actual=direct_proof(claimed["run_id"],name,plan,run["head_branch"])
        if claimed!=actual:raise ValueError("Reused proof differs from actual job/artifact provenance")
        proven[name]=actual
    return plan,proven
