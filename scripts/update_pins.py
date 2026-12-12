#!/usr/bin/env python3
"""Move git-pinned dependencies to the branch tip observed at least two days ago.

Renovate cannot hold these back: git refs carry no release timestamps, so its
minimumReleaseAge never passes for them. Commit dates cannot be trusted either:
the pusher sets them, and an old commit from a PR merged today carries its old
date. So every run records each branch's current tip with this run's own clock,
and a pin only moves to a tip recorded two or more days earlier.

Covers:
  - flake.lock: root inputs of type github (nested inputs come from those
    inputs' own locks)
  - home/.config/nvim/nvim-pack-lock.json: vim.pack plugins hosted on GitHub

A pin only moves forward: to a descendant of the commit it is locked at.

Usage: scripts/update_pins.py <repo root> <observations.json>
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
KEEP = timedelta(days=14)
PACK_LOCK = "home/.config/nvim/nvim-pack-lock.json"
GITHUB_SRC = re.compile(r"^https://github\.com/([^/]+/[^/]+?)(?:\.git)?/?$")
QUOTED_BRANCH = re.compile(r"^'([^']+)'$")


class ApiError(Exception):
    pass


def git_ls_remote(repo, ref):
    """Tip commit of ref (None: the default branch) on GitHub."""
    pattern = "HEAD" if ref is None else f"refs/heads/{ref}"
    try:
        out = subprocess.run(
            ["git", "ls-remote", f"https://github.com/{repo}", pattern],
            capture_output=True, text=True, timeout=60, check=True,
        ).stdout
    except (subprocess.SubprocessError, OSError) as e:
        raise ApiError(f"ls-remote {repo} {pattern}: {e}") from e
    for line in out.splitlines():
        sha, name = line.split("\t")
        if name == pattern:
            return sha
    raise ApiError(f"ls-remote {repo}: no {pattern}")


def github_compare(repo, base, head):
    """GitHub's compare status of head against base: ahead, behind, diverged or identical."""
    req = urllib.request.Request(
        f"https://api.github.com/repos/{repo}/compare/{base}...{head}",
        headers={"Accept": "application/vnd.github+json"},
    )
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token:
        req.add_header("Authorization", "Bearer " + token)
    try:
        with urllib.request.urlopen(req, timeout=30) as res:
            return json.load(res)["status"]
    except (urllib.error.URLError, ValueError, KeyError) as e:
        raise ApiError(f"compare {repo} {base}...{head}: {e}") from e


def cutoff(now):
    return now - AGE


def iso(t):
    return t.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def key(repo, ref):
    return f"{repo}@{ref or 'HEAD'}"


def choose(observations, until):
    """Tips of the newest observation made at or before until, or None."""
    # Times are ISO-8601 UTC ("...Z") written by iso(), so string order is time order.
    old = [o for o in observations if o["time"] <= until]
    return max(old, key=lambda o: o["time"])["tips"] if old else None


def prune(observations, now):
    """Drops observations older than KEEP, except the one choose() would use."""
    keep_from = iso(now - KEEP)
    old = [o for o in observations if o["time"] <= iso(cutoff(now))]
    chosen = max(old, key=lambda o: o["time"]) if old else None
    return [o for o in observations if o["time"] >= keep_from or o is chosen]


def dependencies(root):
    """(kind, name, repo, ref, locked rev) for every pin this script moves."""
    deps = []
    with open(os.path.join(root, PACK_LOCK)) as f:
        for name, plugin in json.load(f)["plugins"].items():
            m = GITHUB_SRC.match(plugin.get("src", ""))
            if not m:
                continue
            version = plugin.get("version")
            ref = None
            if version is not None:
                b = QUOTED_BRANCH.match(version)
                if not b:
                    print(f"skip {name}: version {version} is not a branch", file=sys.stderr)
                    continue
                ref = b.group(1)
            deps.append(("pack", name, m.group(1), ref, plugin["rev"]))
    with open(os.path.join(root, "flake.lock")) as f:
        nodes = json.load(f)["nodes"]
    for name, node_name in nodes["root"]["inputs"].items():
        if not isinstance(node_name, str):  # a `follows` path
            continue
        node = nodes[node_name]
        locked, original = node.get("locked", {}), node.get("original", {})
        # An input fixed to a rev in flake.nix is pinned on purpose.
        if locked.get("type") == "github" and "rev" not in original:
            repo = f"{original['owner']}/{original['repo']}"
            deps.append(("flake", name, repo, original.get("ref"), locked["rev"]))
    return deps


def warn(msg):
    # GitHub Actions shows ::warning:: lines as annotations on the run.
    print(f"::warning::{msg}", file=sys.stderr)


def main(root, observations_path, now=None, ls=git_ls_remote, compare=github_compare, run=None):
    now = now or datetime.now(timezone.utc)
    deps = dependencies(root)
    with open(observations_path) as f:
        observations = json.load(f)

    tips = {}
    for _, _, repo, ref, _ in deps:
        k = key(repo, ref)
        if k in tips:
            continue
        try:
            tips[k] = ls(repo, ref)
        except ApiError as e:
            warn(f"cannot observe {k}: {e}")
    if deps and not tips:
        print("every lookup failed; nothing written", file=sys.stderr)
        return 1

    chosen = choose(observations, iso(cutoff(now))) or {}
    moves = {}
    for kind, name, repo, ref, rev in deps:
        target = chosen.get(key(repo, ref))
        if not target or target == rev:
            continue
        today = tips.get(key(repo, ref))
        if today is None:
            continue  # warned above; cannot tell whether target was withdrawn
        try:
            status = compare(repo, rev, target)
            # A tip force-pushed away upstream is no longer reachable from today's tip.
            still_there = target == today or compare(repo, target, today) == "ahead"
        except ApiError as e:
            warn(f"cannot compare {name}: {e}")
            continue
        if not still_there:
            warn(f"skip {name}: {target[:7]} was withdrawn from {key(repo, ref)}")
            continue
        if status == "diverged":
            warn(f"stuck {name}: {target[:7]} diverged from the locked {rev[:7]}; update it by hand")
            continue
        if status != "ahead":
            print(f"keep {name}: {target[:7]} is {status} of {rev[:7]}", file=sys.stderr)
            continue
        print(f"{name}: {rev[:7]} -> {target[:7]}")
        moves[(kind, name)] = (repo, target)

    observations.append({"time": iso(now), "tips": tips})
    with open(observations_path, "w") as f:
        json.dump(prune(observations, now), f, indent=2)
        f.write("\n")

    pack_moves = {name: t for (kind, name), (_, t) in moves.items() if kind == "pack"}
    if pack_moves:
        pack = os.path.join(root, PACK_LOCK)
        with open(pack) as f:
            data = json.load(f)
        for name, target in pack_moves.items():
            data["plugins"][name]["rev"] = target
        with open(pack, "w") as f:
            # The layout vim.pack writes: sorted keys, two spaces, trailing newline.
            f.write(json.dumps(data, indent=2, sort_keys=True, ensure_ascii=False) + "\n")

    overrides = []
    for (kind, name), (repo, target) in moves.items():
        if kind == "flake":
            overrides += ["--override-input", name, f"github:{repo}/{target}"]
    if overrides:
        argv = ["nix", "flake", "lock", *overrides]
        if run is None:
            subprocess.run(argv, cwd=root, check=True)
        else:
            run(argv)
    return 0


if __name__ == "__main__":  # pragma: no cover (test_wrong_arguments_print_usage runs it in a subprocess)
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1], sys.argv[2]))
