"""Distinguish actual published product changes from verification-only inputs."""
import json
import re
import subprocess
from component_inputs import COMPONENTS, fingerprints_at

RECOVERY_FILE="release-recovery.json"
SHA=re.compile(r"[a-f0-9]{40}")

def git(*args):
    return subprocess.check_output(["git",*args],text=True,encoding="utf-8").strip()

def changed_paths(base,head):
    if not SHA.fullmatch(base) or not SHA.fullmatch(head):
        raise ValueError("Invalid change boundary")
    raw=subprocess.check_output(["git","diff","--name-only","--no-renames","-z",base,head])
    return set(raw.decode("utf-8","surrogateescape").split("\0"))-{""}

def publication_scope(paths):
    """Use distributed product inputs, not the broader test/build impact graph.

    Licenses are packaged by both native projects. Shared fixtures, canonical
    artwork and design sources are verification inputs, not distributed files:
    their native/Pages copies are the actual published inputs.
    """
    publish=set()
    for path in paths:
        if path.startswith("pages/"):
            publish.add("website")
        elif path.startswith("licenses/"):
            publish.update(("android","ios"))
        elif path.startswith("android/") and not path.lower().endswith((".md",".mdx",".rst")):
            if not any(segment in path for segment in ("/src/test/","/src/androidTest/","/src/testFixtures/")):
                publish.add("android")
        elif path.startswith("ios/") and not path.lower().endswith((".md",".mdx",".rst")):
            if not path.startswith(("ios/SwipeMyMediaTests/","ios/SwipeMyMediaUITests/")):
                publish.add("ios")
    return publish

def require_scope(intent,paths):
    expected=publication_scope(paths)
    if set(intent["publish"])!=expected or len(intent["publish"])!=len(expected):
        raise ValueError(f"Publication intent must match changed products: {sorted(expected)}")
    return sorted(expected)

def read_json_at(ref,path):
    if not SHA.fullmatch(ref):raise ValueError("Invalid revision")
    return json.loads(git("show",f"{ref}:{path}"))

def recovery_source(head,run_id,scope,request=None):
    """Explicit, one-time recovery of a previously merged, verified tree.

    The current master may only have changed promotion machinery since that
    revision. All component job input fingerprints must still match. The
    original merged commit, not the infrastructure repair, is tagged.
    """
    request=read_json_at(head,RECOVERY_FILE) if request is None else request
    source=request["source"]
    if not SHA.fullmatch(source) or source==head:
        raise ValueError("Recovery must identify a prior merged source")
    if source not in git("rev-list","--first-parent",head).splitlines():
        raise ValueError("Recovery source is not in master first-parent history")
    if str(request["ci_run_id"])!=str(run_id) or request["scope"]!=sorted(scope):
        raise ValueError("Recovery request does not match verification run or scope")
    paths=changed_paths(source,head)
    if RECOVERY_FILE not in paths or publication_scope(paths):
        raise ValueError("Recovery cannot include a newer product change")
    # Explicitly limit recovery to orchestration/docs; unknown or newly
    # introduced files cannot bypass exact-tree verification.
    if any(not (p.startswith(("scripts/","docs/",".github/workflows/")) or
                p in {RECOVERY_FILE,"release-intent.json","CHANGELOG.md"}) for p in paths):
        raise ValueError("Recovery changes outside release orchestration")
    before,after=fingerprints_at(source),fingerprints_at(head)
    if any(before[name]!=after[name] for name in COMPONENTS):
        raise ValueError("Recovery component inputs differ from verified source")
    original=read_json_at(source,"release-intent.json")
    if sorted(original["publish"])!=sorted(scope):
        raise ValueError("Recovery scope differs from original merged intent")
    return source
