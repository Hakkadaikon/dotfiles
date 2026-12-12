"""Tests for scripts/update_pins.py: picks commits at least two days old."""

import importlib.util
import json
import os
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
_spec = importlib.util.spec_from_file_location("update_pins", ROOT / "scripts" / "update_pins.py")
pins = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(pins)

NOW = datetime(2026, 12, 13, 12, 0, 0, tzinfo=timezone.utc)
UNTIL = "2026-12-11T12:00:00Z"


class FakeGitHub:
    """Stub for the GitHub API: commits per (owner/repo, branch), newest first."""

    def __init__(self, commits=None, default_branches=None, fail=False):
        self.commits = commits or {}
        self.default_branches = default_branches or {}
        self.fail = fail
        self.calls = []

    def __call__(self, path):
        self.calls.append(path)
        if self.fail:
            raise pins.ApiError(path)
        if "/commits?" in path:
            repo, query = path[len("repos/") :].split("/commits?")
            params = dict(p.split("=", 1) for p in query.split("&"))
            until = params["until"]
            listed = self.commits.get((repo, params["sha"]), [])
            return [_commit(s, d) for s, d in listed if d <= until][:1]
        if "/commits/" in path:
            repo, sha = path[len("repos/") :].split("/commits/")
            for (r, _), listed in self.commits.items():
                for s, d in listed:
                    if r == repo and s == sha:
                        return _commit(s, d)
            raise pins.ApiError(path)
        repo = path[len("repos/") :]
        return {"default_branch": self.default_branches.get(repo, "main")}


def _commit(sha, date):
    return {"sha": sha, "commit": {"committer": {"date": date}}}


def _write(path, data):
    Path(path).write_text(json.dumps(data, indent=2, sort_keys=True) + "\n")


class CandidateTest(unittest.TestCase):
    def test_cutoff_is_exactly_two_days_before_now(self):
        self.assertEqual(UNTIL, pins.iso(pins.cutoff(NOW)))

    def test_candidate_asks_for_commits_until_two_days_ago(self):
        gh = FakeGitHub({("o/r", "main"): [("new", "2026-12-12T00:00:00Z"), ("aged", "2026-12-10T00:00:00Z")]})
        self.assertEqual(("aged", "2026-12-10T00:00:00Z"), pins.aged_commit(gh, "o/r", "main", UNTIL))
        self.assertIn("repos/o/r/commits?sha=main&until=" + UNTIL + "&per_page=1", gh.calls)

    def test_no_aged_commit_leaves_dependency(self):
        gh = FakeGitHub({("o/r", "main"): [("new", "2026-12-12T00:00:00Z")]})
        self.assertIsNone(pins.aged_commit(gh, "o/r", "main", UNTIL))

    def test_candidate_not_newer_than_lock_is_ignored(self):
        self.assertFalse(pins.newer("2026-12-10T00:00:00Z", "2026-12-10T00:00:00Z"))
        self.assertFalse(pins.newer("2026-12-09T00:00:00Z", "2026-12-10T00:00:00Z"))
        self.assertTrue(pins.newer("2026-12-10T00:00:01Z", "2026-12-10T00:00:00Z"))


class PackTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.path = os.path.join(self.dir.name, "nvim-pack-lock.json")

    def tearDown(self):
        self.dir.cleanup()

    def test_pack_rewrites_rev_and_keeps_format(self):
        _write(self.path, {"plugins": {"a.nvim": {"rev": "old", "src": "https://github.com/o/a.nvim"}}})
        gh = FakeGitHub({("o/a.nvim", "main"): [("aged", "2026-12-10T00:00:00Z"), ("old", "2026-12-01T00:00:00Z")]})
        self.assertTrue(pins.update_pack(self.path, gh, UNTIL))
        expected = '{\n  "plugins": {\n    "a.nvim": {\n      "rev": "aged",\n      "src": "https://github.com/o/a.nvim"\n    }\n  }\n}\n'
        self.assertEqual(expected, Path(self.path).read_text())

    def test_pack_follows_version_branch_or_default_branch(self):
        _write(
            self.path,
            {
                "plugins": {
                    "a": {"rev": "a0", "src": "https://github.com/o/a", "version": "'dev'"},
                    "b": {"rev": "b0", "src": "https://github.com/o/b"},
                }
            },
        )
        gh = FakeGitHub(
            {
                ("o/a", "dev"): [("a1", "2026-12-10T00:00:00Z"), ("a0", "2026-12-01T00:00:00Z")],
                ("o/b", "trunk"): [("b1", "2026-12-10T00:00:00Z"), ("b0", "2026-12-01T00:00:00Z")],
            },
            default_branches={"o/b": "trunk"},
        )
        pins.update_pack(self.path, gh, UNTIL)
        plugins = json.loads(Path(self.path).read_text())["plugins"]
        self.assertEqual(("a1", "b1"), (plugins["a"]["rev"], plugins["b"]["rev"]))

    def test_pack_skips_non_branch_version(self):
        _write(
            self.path,
            {
                "plugins": {
                    "a": {"rev": "a0", "src": "https://github.com/o/a", "version": "vim.version.range('1.*')"},
                    "b": {"rev": "b0", "src": "https://github.com/o/b"},
                }
            },
        )
        gh = FakeGitHub({("o/b", "main"): [("b1", "2026-12-10T00:00:00Z"), ("b0", "2026-12-01T00:00:00Z")]})
        pins.update_pack(self.path, gh, UNTIL)
        plugins = json.loads(Path(self.path).read_text())["plugins"]
        self.assertEqual(("a0", "b1"), (plugins["a"]["rev"], plugins["b"]["rev"]))
        self.assertFalse(any("o/a" in c for c in gh.calls))


def _flake_lock(nodes, root_inputs):
    return {"nodes": {"root": {"inputs": root_inputs}, **nodes}, "root": "root", "version": 7}


def _gh_node(owner, repo, rev, last_modified, ref=None):
    original = {"owner": owner, "repo": repo, "type": "github"}
    if ref:
        original["ref"] = ref
    return {"locked": {"lastModified": last_modified, "owner": owner, "repo": repo, "rev": rev, "type": "github"}, "original": original}


DEC_01 = int(datetime(2026, 12, 1, tzinfo=timezone.utc).timestamp())


class FlakeTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.path = os.path.join(self.dir.name, "flake.lock")

    def tearDown(self):
        self.dir.cleanup()

    def test_flake_overrides_only_changed_github_inputs(self):
        _write(
            self.path,
            _flake_lock(
                {
                    "nixpkgs_2": _gh_node("nixos", "nixpkgs", "n0", DEC_01, ref="nixos-unstable"),
                    "utils": _gh_node("numtide", "flake-utils", "u0", DEC_01),
                },
                {"nixpkgs": "nixpkgs_2", "utils": "utils"},
            ),
        )
        gh = FakeGitHub(
            {
                ("nixos/nixpkgs", "nixos-unstable"): [("n1", "2026-12-10T00:00:00Z")],
                ("numtide/flake-utils", "main"): [("u0", "2026-12-01T00:00:00Z")],
            }
        )
        self.assertEqual(["--override-input", "nixpkgs", "github:nixos/nixpkgs/n1"], pins.flake_overrides(self.path, gh, UNTIL))

    def test_flake_skips_non_github_inputs(self):
        _write(
            self.path,
            _flake_lock(
                {"local": {"locked": {"path": "/x", "type": "path"}, "original": {"path": "/x", "type": "path"}}},
                {"local": "local", "follower": ["local"]},
            ),
        )
        gh = FakeGitHub()
        self.assertEqual([], pins.flake_overrides(self.path, gh, UNTIL))
        self.assertEqual([], gh.calls)


class MainTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.root = Path(self.dir.name)
        (self.root / "home/.config/nvim").mkdir(parents=True)
        self.pack = self.root / "home/.config/nvim/nvim-pack-lock.json"
        _write(self.pack, {"plugins": {"a": {"rev": "a0", "src": "https://github.com/o/a"}}})
        _write(self.root / "flake.lock", _flake_lock({"u": _gh_node("o", "u", "u0", DEC_01)}, {"u": "u"}))
        self.runs = []

    def tearDown(self):
        self.dir.cleanup()

    def run_main(self, gh):
        return pins.main(str(self.root), gh, self.runs.append, NOW)

    def test_nothing_newer_writes_nothing(self):
        before = self.pack.read_text()
        gh = FakeGitHub({("o/a", "main"): [("a0", "2026-12-01T00:00:00Z")], ("o/u", "main"): [("u0", "2026-12-01T00:00:00Z")]})
        self.assertEqual(0, self.run_main(gh))
        self.assertEqual([], self.runs)
        self.assertEqual(before, self.pack.read_text())

    def test_api_failure_exits_nonzero_and_writes_nothing(self):
        before = self.pack.read_text()
        self.assertNotEqual(0, self.run_main(FakeGitHub(fail=True)))
        self.assertEqual([], self.runs)
        self.assertEqual(before, self.pack.read_text())

    def test_main_runs_nix_flake_lock_with_overrides(self):
        gh = FakeGitHub({("o/a", "main"): [("a0", "2026-12-01T00:00:00Z")], ("o/u", "main"): [("u1", "2026-12-10T00:00:00Z")]})
        self.assertEqual(0, self.run_main(gh))
        self.assertEqual([["nix", "flake", "lock", "--override-input", "u", "github:o/u/u1"]], self.runs)


if __name__ == "__main__":
    unittest.main()
