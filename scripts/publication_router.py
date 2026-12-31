"""Route master merges to exactly the required verified publication.

A push is never a build trigger. Find an already completed successful plan
whose exact tree matches the merged source and whose intent matches the actual
change scope. Missing proof or unadvanced versions fail closed.
"""
import json
import os
import subprocess
from pathlib import Path
from release_scope import RECOVERY_FILE, SHA, changed_paths, publication_scope, require_scope, read_json_at, recovery_source
from release_plan import resolve, version_at
from release_tags import publication_tags
from verification_provenance import api, paged, trusted_run, load_plan, collect_verified, git

def actual_intent(source,expected,base=None):
    intent=read_json_at(source,"release-intent.json")
    if base is not None:
        if intent["base"]!=base:
            raise ValueError("Release intent base differs from prior master revision")
        publication_tags(intent,allow_legacy=False)
    require_scope(intent,changed_paths(intent["base"],source))
    if sorted(intent["publish"])!=sorted(expected):
        raise ValueError("Release intent differs from required publication")
    before={p:version_at(intent["base"],p) for p in ("android","ios")}
    after={p:version_at(source,p) for p in ("android","ios")}
    resolve(intent,[],before,after)
    return intent

def find_verified(source,intent,run_id=None):
    tree=git("rev-parse",source+"^{tree}")
    candidates=[api("actions/runs/"+str(run_id))] if run_id else paged(
        "actions/workflows/ci.yml/runs?status=success","workflow_runs")
    for run in candidates:
        sha=run.get("head_sha")
        if not trusted_run(run,sha) or run.get("conclusion")!="success":continue
        if subprocess.run(["git","cat-file","-e",sha+"^{commit}"],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode:
            if subprocess.run(["git","fetch","origin",sha],check=False).returncode:continue
        if git("rev-parse",sha+"^{tree}")!=tree:continue
        try:
            _,plan,_=load_plan(str(run["id"]))
        except (ValueError,KeyError,TypeError) as error:
            print(f"Reject candidate {run['id']}: {error}")
            continue
        if (plan["base"],plan["publish"],publication_tags(plan),plan["tree"])!=(intent["base"],sorted(intent["publish"]),publication_tags(intent),tree):
            continue
        return str(run["id"])
    raise ValueError("No successful exact-tree verification matching the release intent; refusing publication")

def route(event_name,event,head):
    if event_name=="push":
        before=event.get("before","")
        if not SHA.fullmatch(before) or not SHA.fullmatch(head) or event.get("after")!=head:
            raise ValueError("Invalid master push boundary")
        if subprocess.run(["git","merge-base","--is-ancestor",before,head],check=False).returncode:
            raise ValueError("Non-fast-forward master push refused")
        paths=changed_paths(before,head)
        scope=publication_scope(paths)
        recovery_changed=RECOVERY_FILE in paths and subprocess.run(["git","cat-file","-e",f"{head}:{RECOVERY_FILE}"],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode==0
        if recovery_changed:
            if scope:raise ValueError("Recovery and new product publication cannot be combined")
            request=read_json_at(head,RECOVERY_FILE)
            requested=request["scope"];run_id=str(request["ci_run_id"])
            if not run_id.isdecimal():raise ValueError("Invalid recovery CI run")
            source=recovery_source(head,run_id,requested,request)
            intent=actual_intent(source,requested)
        elif scope:
            source=head
            intent=actual_intent(source,scope,before)
            run_id=None
        else:
            print("No distributed product changes; skip publication")
            return None
    elif event_name=="workflow_dispatch":
        inputs=event["inputs"]
        run_id=inputs["ci_run_id"]
        requested=inputs["scope"].split(",")
        if requested!=sorted(set(requested)) or not run_id.isdecimal():
            raise ValueError("Invalid explicit publication request")
        source=head
        run=api("actions/runs/"+run_id)
        if not trusted_run(run,run.get("head_sha")) or run.get("conclusion")!="success":
            raise ValueError("Untrusted explicit verification run")
        sha=run["head_sha"]
        git("fetch","origin",sha)
        if git("rev-parse",sha+"^{tree}")!=git("rev-parse",head+"^{tree}"):
            source=recovery_source(head,run_id,requested)
        intent=actual_intent(source,requested)
    else:raise ValueError("Unsupported publication event")
    if not intent["publish"]:raise ValueError("Nothing authorized for publication")
    run_id=find_verified(source,intent,run_id)
    result={"source_sha":source,"run_id":run_id,"scope":",".join(sorted(intent["publish"])),"repair_sha":"","repair_branch":""}
    if source!=head:
        # The recovery orchestration itself is separately verified, without
        # requiring a second Android/iOS/site build. Its plan publishes nothing.
        repair_intent=actual_intent(head,[])
        repair_id=find_verified(head,repair_intent)
        repair_run=api("actions/runs/"+repair_id)
        repair_sha=repair_run["head_sha"]
        repair_plan,proofs=collect_verified(repair_id,repair_sha,git("rev-parse",head+"^{tree}"))
        if repair_plan["publish"] or "shared" not in proofs:
            raise ValueError("Recovery orchestration must pass non-publishing shared verification")
        result.update(repair_sha=repair_sha,repair_branch=repair_run["head_branch"])
    return result

def main():
    if os.environ.get("GITHUB_REF")!="refs/heads/master":
        raise ValueError("Publication routing requires master")
    head=git("rev-parse","HEAD")
    result=route(os.environ["GITHUB_EVENT_NAME"],json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text(encoding="utf-8")),head)
    with open(os.environ["GITHUB_OUTPUT"],"a",encoding="utf-8") as out:
        out.write("publish="+("true" if result else "false")+"\n")
        if result:
            for k,v in result.items():out.write(f"{k}={v}\n")
    print(json.dumps(result,indent=2))

if __name__=="__main__":main()
