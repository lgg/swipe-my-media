"""Validate explicit publication intent and derive verification impact from the exact source tree."""
import json
import os
import re
import subprocess
from pathlib import Path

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
    required = set(publish)
    for path in paths:
        if path.startswith("android/"):
            required.add("android")
        elif path.startswith("ios/"):
            required.add("ios")
        elif path.startswith("pages/"):
            required.add("website")
        elif path.startswith(("shared/", "licenses/", ".github/workflows/")) or path in ("scripts/release_plan.py","scripts/promote_release.py","scripts/verify_publication.py"):
            required.update(COMPONENTS)
        elif path.startswith(("scripts/tests/test_install","scripts/generate_release_metadata.py","scripts/tests/test_metadata.py")):
            required.add("website")
        elif path in ("README.md", "docs/INSTALLERS.md"):
            required.add("website")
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
    paths = git("diff","--name-only",base,sha).splitlines()
    before = {p: version_at(base,p) for p in ("android","ios")}
    after = {p: version_at(sha,p) for p in ("android","ios")}
    publish, checks = resolve(intent,paths,before,after)
    return dict(publish=publish,checks=checks,tag=intent.get("tag"),base=base,sha=sha,tree=git("rev-parse","HEAD^{tree}"),versions=after,run_id=os.environ.get("GITHUB_RUN_ID"),run_attempt=int(os.environ.get("GITHUB_RUN_ATTEMPT","1")))

if __name__ == "__main__":
    result=plan()
    Path("verification-plan.json").write_text(json.dumps(result,indent=2)+"\n")
    with open(os.environ["GITHUB_OUTPUT"],"a") as out:
        for component in COMPONENTS:
            out.write(f"{component}={'true' if component in result['checks'] else 'false'}\n")
