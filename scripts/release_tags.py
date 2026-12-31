"""One source of truth for platform release tags; legacy tags are read-only history."""
import re

NATIVE = {"android", "ios"}
VERSION = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+")
TAG = re.compile(r"(?:(android|ios)-)?v([0-9]+\.[0-9]+\.[0-9]+)")


def tag_version(tag, platform, *, allow_legacy=True):
    match = TAG.fullmatch(tag) if isinstance(tag, str) else None
    if platform not in NATIVE or not match or (match[1] != platform and not (allow_legacy and match[1] is None)):
        raise ValueError(f"Invalid {platform} release tag: {tag!r}")
    return match[2]


def validate_tags(tags, native, *, allow_legacy=False):
    if not isinstance(tags, dict) or set(tags) != set(native) or not set(native) <= NATIVE:
        raise ValueError("Release tags must match the selected native components exactly")
    for platform, tag in tags.items():
        tag_version(tag, platform, allow_legacy=allow_legacy)
    # A legacy shared tag is permissible only in historical records, never mixed with new tags.
    legacy = [tag for tag in tags.values() if tag.startswith("v")]
    if legacy and (len(legacy) != len(tags) or len(set(legacy)) != 1):
        raise ValueError("Cannot mix legacy and platform release tags")
    return dict(sorted(tags.items()))


def publication_tags(record, *, allow_legacy=True):
    """Normalize intent/plan. Old exact-tree proofs remain readable for recovery."""
    native = set(record["publish"]) & NATIVE
    if "tags" in record:
        if "tag" in record:
            raise ValueError("Conflicting release tag schemas")
        return validate_tags(record["tags"], native)
    if not allow_legacy:
        raise ValueError("New verification requires a platform tags mapping (including {} for no native release)")
    tag = record.get("tag")
    if bool(native) != bool(tag) or (tag and not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag)):
        raise ValueError("Invalid historical release tag")
    return validate_tags({platform: tag for platform in native}, native, allow_legacy=True)


def release_groups(tags):
    """Group immutable artifacts by their actual GitHub release tag."""
    groups = {}
    for platform, tag in validate_tags(tags, tags.keys(), allow_legacy=True).items():
        groups.setdefault(tag, []).append(platform)
    return dict(sorted(groups.items()))
