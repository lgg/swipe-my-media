"""Content-addressed CI input graph.

The planner and promotion code deliberately are not native compiler inputs. A
job's runner/steps/global execution defaults are inputs, as are all tracked
files consumed by that component. Unknown root inputs fail conservatively.
"""
import hashlib
import json
import re
import subprocess
from functools import lru_cache

COMPONENTS={"android","ios","website"}
JOBS=COMPONENTS|{"shared"}
WORKFLOW=".github/workflows/ci.yml"
WEBSITE_FILES={"README.md","docs/INSTALLERS.md","scripts/tests/test_install.js","scripts/generate_release_metadata.py"}
NONBUILD_ROOT={"CHANGELOG.md","release-intent.json","release-recovery.json","AGENTS.md"}

def path_jobs(path):
    if path.startswith("android/"):return {"android","shared"}
    if path.startswith("ios/"):return {"ios","shared"}
    if path.startswith("pages/") or path in WEBSITE_FILES:return {"website","shared"}
    if path.startswith(("shared/","licenses/",".github/actions/")):return JOBS.copy()
    if path.startswith("docs/") or path in NONBUILD_ROOT:return set()
    if path.startswith(("scripts/",".github/")):return {"shared"}
    # New root dependencies are not silently ignored.
    return JOBS.copy()

def workflow_job_signature(content,name):
    """Fingerprint actual execution, not plan/dispatch/concurrency changes.

    CI defines the four jobs at the standard two-space YAML indentation.
    Preserve all job fields (including if/needs), and all global execution
    fields. Unknown top-level fields are retained; missing/ambiguous jobs do
    not match a valid job. A workflow rewrite is conservatively a cache miss.
    """
    header,sep,body=content.partition("\njobs:\n")
    if not sep:return "absent:"+content
    top=list(re.finditer(r"(?m)^[^\s#][^:\n]*:",header))
    execution=[]
    for i,m in enumerate(top):
        key=m.group().split(":",1)[0]
        if key not in {"name","on","concurrency"}:
            end=top[i+1].start() if i+1<len(top) else len(header)
            execution.append(header[m.start():end].rstrip())
    jobs=list(re.finditer(r"(?m)^  ([A-Za-z0-9_-]+):[ \t]*$",body))
    matches=[i for i,m in enumerate(jobs) if m.group(1)==name]
    if len(matches)!=1:return "absent:"+content
    i=matches[0]
    end=jobs[i+1].start() if i+1<len(jobs) else len(body)
    return "\n".join(execution)+"\n"+body[jobs[i].start():end].rstrip()

def fingerprints(entries,workflow):
    result={name:[] for name in JOBS}
    for path,identity in sorted(entries.items()):
        for name in path_jobs(path):
            result[name].append((path,identity))
    for name in JOBS:
        if name!="shared":
            result[name].append((".github/workflows/ci.yml#"+name,workflow_job_signature(workflow,name)))
    return {name:hashlib.sha256(json.dumps(values,separators=(",",":"),ensure_ascii=True).encode()).hexdigest()
            for name,values in result.items()}

@lru_cache(maxsize=64)
def fingerprints_at(ref):
    if not re.fullmatch(r"[a-f0-9]{40}",ref):raise ValueError("Invalid source revision")
    raw=subprocess.check_output(["git","ls-tree","-r","-z",ref])
    entries={}
    for entry in raw.split(b"\0"):
        if not entry:continue
        identity,path=entry.split(b"\t",1)
        entries[path.decode("utf-8","surrogateescape")]=identity.decode("ascii")
    workflow=subprocess.check_output(["git","show",f"{ref}:{WORKFLOW}"],text=True,encoding="utf-8")
    return fingerprints(entries,workflow)

def affected(before,after):
    return {name for name in JOBS if before[name]!=after[name]}
