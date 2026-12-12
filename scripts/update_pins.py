#!/usr/bin/env python3
"""Move git-pinned dependencies to the newest commit that is at least two days old.

Renovate cannot hold these back: git refs carry no release timestamps, so its
minimumReleaseAge never passes for them. This covers:
  - flake.lock: root inputs of type github (nested inputs come from those
    inputs' own locks, so they are as old as their parent commit)
  - home/.config/nvim/nvim-pack-lock.json: vim.pack plugins hosted on GitHub

Never moves a pin backwards. Usage: scripts/update_pins.py [repo root]
"""

import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone

AGE = timedelta(days=2)
PACK_LOCK = "home/.config/nvim/nvim-pack-lock.json"
GITHUB_SRC = re.compile(r"^https://github\.com/([^/]+/[^/]+?)(?:\.git)?/?$")
QUOTED_BRANCH = re.compile(r"^'([^']+)'$")


class ApiError(Exception):
    pass


def github_get(path):
    req = urllib.request.Request("https://api.github.com/" + path, headers={"Accept": "application/vnd.github+json"})
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token:
        req.add_header("Authorization", "Bearer " + token)
    try:
        with urllib.request.urlopen(req, timeout=30) as res:
            return json.load(res)
    except (urllib.error.URLError, ValueError) as e:
        raise ApiError(f"{path}: {e}") from e


def cutoff(now):
    return now - AGE


def iso(t):
    return t.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def newer(candidate, locked):
    # Both are ISO-8601 UTC ("...Z"), so string order is time order.
    return candidate > locked


def aged_commit(get, repo, branch, until):
    """Newest (sha, date) on branch committed at or before until, or None."""
    listed = get(f"repos/{repo}/commits?sha={branch}&until={until}&per_page=1")
    if not listed:
        return None
    return listed[0]["sha"], listed[0]["commit"]["committer"]["date"]


def commit_date(get, repo, sha):
    return get(f"repos/{repo}/commits/{sha}")["commit"]["committer"]["date"]


def default_branch(get, repo):
    return get(f"repos/{repo}")["default_branch"]


def _render(data):
    # The layout vim.pack writes: sorted keys, two spaces, trailing newline.
    return json.dumps(data, indent=2, sort_keys=True, ensure_ascii=False) + "\n"


def pack_updates(path, get, until):
    """New lockfile data with aged revs, or None when nothing moves."""
    with open(path) as f:
        data = json.load(f)
    changed = False
    for name, plugin in data["plugins"].items():
        m = GITHUB_SRC.match(plugin.get("src", ""))
        if not m:
            continue
        repo = m.group(1)
        version = plugin.get("version")
        if version is None:
            branch = default_branch(get, repo)
        else:
            b = QUOTED_BRANCH.match(version)
            if not b:
                print(f"skip {name}: version {version} is not a branch", file=sys.stderr)
                continue
            branch = b.group(1)
        found = aged_commit(get, repo, branch, until)
        if found and found[0] != plugin["rev"] and newer(found[1], commit_date(get, repo, plugin["rev"])):
            print(f"{name}: {plugin['rev'][:7]} -> {found[0][:7]} ({found[1]})")
            plugin["rev"] = found[0]
            changed = True
    return data if changed else None


def update_pack(path, get, until):
    data = pack_updates(path, get, until)
    if data is None:
        return False
    with open(path, "w") as f:
        f.write(_render(data))
    return True


def flake_overrides(path, get, until):
    """`--override-input` arguments moving root github inputs to aged commits."""
    with open(path) as f:
        nodes = json.load(f)["nodes"]
    args = []
    for name, ref in nodes["root"]["inputs"].items():
        if not isinstance(ref, str):  # a `follows` path
            continue
        node = nodes[ref]
        locked, original = node.get("locked", {}), node.get("original", {})
        if locked.get("type") != "github":
            continue
        repo = f"{original['owner']}/{original['repo']}"
        branch = original.get("ref") or default_branch(get, repo)
        found = aged_commit(get, repo, branch, until)
        if found and found[0] != locked["rev"] and newer(found[1], iso(datetime.fromtimestamp(locked["lastModified"], timezone.utc))):
            print(f"{name}: {locked['rev'][:7]} -> {found[0][:7]} ({found[1]})")
            args += ["--override-input", name, f"github:{repo}/{found[0]}"]
    return args


def main(root, get=github_get, run=None, now=None):
    until = iso(cutoff(now or datetime.now(timezone.utc)))
    pack = os.path.join(root, PACK_LOCK)
    try:
        # Ask the API for everything before writing anything.
        pack_data = pack_updates(pack, get, until)
        overrides = flake_overrides(os.path.join(root, "flake.lock"), get, until)
    except ApiError as e:
        print(f"GitHub API failed: {e}", file=sys.stderr)
        return 1
    if pack_data is not None:
        with open(pack, "w") as f:
            f.write(_render(pack_data))
    if overrides:
        argv = ["nix", "flake", "lock", *overrides]
        if run is None:
            subprocess.run(argv, cwd=root, check=True)
        else:
            run(argv)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else os.getcwd()))
