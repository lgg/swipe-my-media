"""Exact-tree verification provenance, including failed-job retries and extensions."""
import json
import os
import subprocess
import tempfile
from pathlib import Path

COMPONENTS={"android","ios","website"}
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

def trusted_run(run,sha):
    return (run.get("head_sha")==sha and run.get("path")==".github/workflows/ci.yml"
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
    return {k:plan[k] for k in ("sha","tree","base","publish","tag","versions")}

def expansion(current,previous,extra):
    if invariant(current)!=invariant(previous):raise ValueError("Cannot reuse different tree/intent")
    old=set(previous["checks"]);required=set(current["checks"])
    if not extra or not extra<=COMPONENTS-old or not required<=old|extra:
        raise ValueError("Expansion must select only newly required checks")
    return sorted(old|extra),sorted(extra)

def collect_verified(run_id,sha,tree,visited=None):
    run_id=str(run_id); visited=set() if visited is None else visited
    if not run_id.isdecimal() or run_id in visited:raise ValueError("Invalid provenance chain")
    visited.add(run_id)
    run=api("actions/runs/"+run_id)
    if not trusted_run(run,sha) or run.get("conclusion")!="success":raise ValueError("Untrusted or unsuccessful verification")
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(["gh","run","download",run_id,"-n","verification-plan","-D",tmp,"--repo",REPO],check=True)
        plan=json.loads((Path(tmp)/"verification-plan.json").read_text())
    if (str(plan["run_id"]),plan["sha"],plan["tree"])!=(run_id,sha,tree):raise ValueError("Invalid plan provenance")
    checks=set(plan["checks"]);execute=set(plan.get("execute",["shared",*checks]))
    if not checks<=COMPONENTS:raise ValueError("Invalid verified checks")
    latest=required_jobs(plan,sha,attempts_for(run_id,run))
    prior=plan.get("reuse_run_id")
    if prior:
        if int(prior)>=int(run_id):raise ValueError("Non-ancestral run")
        old,provenance=collect_verified(prior,sha,tree,visited)
        if invariant(old)!=invariant(plan) or execute!=checks-set(old["checks"]) or not set(old["checks"])<checks:
            raise ValueError("Invalid expanded scope")
    else:
        if execute!=checks|{"shared"}:raise ValueError("Incomplete initial scope")
        provenance={}
    provenance.update({name:(run_id,latest[name][0]) for name in execute})
    if not checks|{"shared"}<=provenance.keys():raise ValueError("Missing proven checks")
    return plan,provenance
