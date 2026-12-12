"""Tests for scripts/update_pins.py: moves git pins to branch tips observed two days ago."""

import contextlib
import importlib.util
import io
import json
import os
import sys
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
_spec = importlib.util.spec_from_file_location("update_pins", ROOT / "scripts" / "update_pins.py")
pins = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(pins)

NOW = datetime(2026, 12, 13, 12, 0, 0, tzinfo=timezone.utc)


def ago(**kw):
    return pins.iso(NOW - timedelta(**kw))


def _write(path, data):
    Path(path).write_text(json.dumps(data, indent=2, sort_keys=True) + "\n")


def _gh_node(owner, repo, rev, ref=None):
    original = {"owner": owner, "repo": repo, "type": "github"}
    if ref:
        original["ref"] = ref
    locked = {"lastModified": 0, "owner": owner, "repo": repo, "rev": rev, "type": "github"}
    return {"locked": locked, "original": original}


class Repo:
    """A scratch repo root with a pack lockfile, a flake.lock and an observations file."""

    def __init__(self, plugins=None, flake_nodes=None, flake_inputs=None, observations=None):
        self.dir = tempfile.TemporaryDirectory()
        self.root = Path(self.dir.name)
        (self.root / "home/.config/nvim").mkdir(parents=True)
        self.pack = self.root / "home/.config/nvim/nvim-pack-lock.json"
        self.flake = self.root / "flake.lock"
        self.obs = self.root / "observations.json"
        _write(self.pack, {"plugins": plugins or {}})
        _write(self.flake, {"nodes": {"root": {"inputs": flake_inputs or {}}, **(flake_nodes or {})}, "root": "root", "version": 7})
        _write(self.obs, observations or [])
        self.runs = []

    def main(self, tips, compares=None):
        """Runs main with ls-remote answering from tips and compare from compares (default: ahead)."""
        self.ls_calls = []

        def ls(repo, ref):
            self.ls_calls.append((repo, ref))
            key = f"{repo}@{ref or 'HEAD'}"
            if key not in tips:
                raise pins.ApiError(key)
            return tips[key]

        def compare(repo, base, head):
            status = (compares or {}).get((repo, base, head), "ahead")
            if status == "error":
                raise pins.ApiError(repo)
            return status

        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            return pins.main(str(self.root), str(self.obs), NOW, ls, compare, self.runs.append)

    def plugins(self):
        return json.loads(self.pack.read_text())["plugins"]

    def observations(self):
        return json.loads(self.obs.read_text())

    def close(self):
        self.dir.cleanup()


class ChooseTest(unittest.TestCase):
    def test_cutoff_is_exactly_two_days_before_now(self):
        self.assertEqual("2026-12-11T12:00:00Z", pins.iso(pins.cutoff(NOW)))

    def test_chooses_newest_observation_at_least_two_days_old(self):
        observations = [
            {"time": ago(days=3), "tips": {"k": "three"}},
            {"time": ago(days=2), "tips": {"k": "two"}},
            {"time": ago(days=2) .replace("12:00:00", "12:00:01"), "tips": {"k": "too-new"}},
            {"time": ago(days=1), "tips": {"k": "one"}},
        ]
        self.assertEqual({"k": "two"}, pins.choose(observations, pins.iso(pins.cutoff(NOW))))

    def test_prunes_old_observations_but_keeps_the_chosen_one(self):
        chosen = {"time": ago(days=20), "tips": {"k": "chosen"}}
        observations = [{"time": ago(days=30), "tips": {"k": "gone"}}, chosen, {"time": ago(days=1), "tips": {"k": "new"}}]
        self.assertEqual([chosen, observations[2]], pins.prune(observations, NOW))
        recent = {"time": ago(days=13), "tips": {}}
        self.assertEqual([recent, chosen | {"time": ago(days=3)}], pins.prune([{"time": ago(days=15), "tips": {}}, recent, chosen | {"time": ago(days=3)}], NOW))


class MainTest(unittest.TestCase):
    def tearDown(self):
        self.repo.close()

    def test_records_current_tips_with_runner_time(self):
        self.repo = Repo(plugins={"a": {"rev": "a0", "src": "https://github.com/o/a"}})
        self.assertEqual(0, self.repo.main({"o/a@HEAD": "a9"}))
        self.assertEqual([{"time": pins.iso(NOW), "tips": {"o/a@HEAD": "a9"}}], self.repo.observations())

    def test_no_old_enough_observation_changes_nothing(self):
        self.repo = Repo(
            plugins={"a": {"rev": "a0", "src": "https://github.com/o/a"}},
            observations=[{"time": ago(days=1), "tips": {"o/a@HEAD": "a1"}}],
        )
        before = self.repo.pack.read_text()
        self.assertEqual(0, self.repo.main({"o/a@HEAD": "a2"}))
        self.assertEqual(before, self.repo.pack.read_text())

    def test_pack_rewrites_rev_and_keeps_format(self):
        self.repo = Repo(
            plugins={"a.nvim": {"rev": "old", "src": "https://github.com/o/a.nvim"}},
            observations=[{"time": ago(days=2), "tips": {"o/a.nvim@HEAD": "aged"}}],
        )
        self.assertEqual(0, self.repo.main({"o/a.nvim@HEAD": "newest"}))
        expected = '{\n  "plugins": {\n    "a.nvim": {\n      "rev": "aged",\n      "src": "https://github.com/o/a.nvim"\n    }\n  }\n}\n'
        self.assertEqual(expected, self.repo.pack.read_text())

    def test_only_observed_tips_are_chosen(self):
        # Commits between observations (e.g. an old PR commit merged later) are never candidates.
        self.repo = Repo(
            plugins={"a": {"rev": "a0", "src": "https://github.com/o/a"}},
            observations=[{"time": ago(days=4), "tips": {"o/a@HEAD": "a1"}}, {"time": ago(days=1), "tips": {"o/a@HEAD": "a3"}}],
        )
        self.repo.main({"o/a@HEAD": "a4"})
        self.assertEqual("a1", self.repo.plugins()["a"]["rev"])

    def test_moves_only_to_descendants_of_the_lock(self):
        plugins = {n: {"rev": f"{n}0", "src": f"https://github.com/o/{n}"} for n in ("ahead", "behind", "diverged")}
        tips = {f"o/{n}@HEAD": f"{n}1" for n in plugins}
        self.repo = Repo(plugins=plugins, observations=[{"time": ago(days=3), "tips": tips}])
        self.repo.main(tips, {("o/behind", "behind0", "behind1"): "behind", ("o/diverged", "diverged0", "diverged1"): "diverged"})
        self.assertEqual(["ahead1", "behind0", "diverged0"], [p["rev"] for _, p in sorted(self.repo.plugins().items())])

    def test_pack_follows_version_branch_or_default_branch(self):
        self.repo = Repo(
            plugins={
                "a": {"rev": "a0", "src": "https://github.com/o/a", "version": "'dev'"},
                "b": {"rev": "b0", "src": "https://github.com/o/b"},
            },
            observations=[{"time": ago(days=3), "tips": {"o/a@dev": "a1", "o/b@HEAD": "b1"}}],
        )
        self.repo.main({"o/a@dev": "a2", "o/b@HEAD": "b2"})
        self.assertEqual({("o/a", "dev"), ("o/b", None)}, set(self.repo.ls_calls))
        self.assertEqual(("a1", "b1"), (self.repo.plugins()["a"]["rev"], self.repo.plugins()["b"]["rev"]))

    def test_pack_skips_non_branch_version(self):
        self.repo = Repo(
            plugins={
                "a": {"rev": "a0", "src": "https://github.com/o/a", "version": "vim.version.range('1.*')"},
                "b": {"rev": "b0", "src": "https://github.com/o/b"},
            },
            observations=[{"time": ago(days=3), "tips": {"o/b@HEAD": "b1"}}],
        )
        self.repo.main({"o/b@HEAD": "b2"})
        self.assertEqual([("o/b", None)], self.repo.ls_calls)
        self.assertEqual(("a0", "b1"), (self.repo.plugins()["a"]["rev"], self.repo.plugins()["b"]["rev"]))

    def test_flake_overrides_only_changed_github_inputs(self):
        self.repo = Repo(
            flake_nodes={"nixpkgs_2": _gh_node("nixos", "nixpkgs", "n0", ref="nixos-unstable"), "utils": _gh_node("numtide", "flake-utils", "u0")},
            flake_inputs={"nixpkgs": "nixpkgs_2", "utils": "utils"},
            observations=[{"time": ago(days=3), "tips": {"nixos/nixpkgs@nixos-unstable": "n1", "numtide/flake-utils@HEAD": "u0"}}],
        )
        self.assertEqual(0, self.repo.main({"nixos/nixpkgs@nixos-unstable": "n2", "numtide/flake-utils@HEAD": "u1"}))
        self.assertEqual([["nix", "flake", "lock", "--override-input", "nixpkgs", "github:nixos/nixpkgs/n1"]], self.repo.runs)

    def test_flake_skips_non_github_inputs(self):
        local = {"locked": {"path": "/x", "type": "path"}, "original": {"path": "/x", "type": "path"}}
        self.repo = Repo(flake_nodes={"local": local}, flake_inputs={"local": "local", "follower": ["local"]})
        self.repo.main({})
        self.assertEqual([], self.repo.ls_calls)
        self.assertEqual([], self.repo.runs)

    def test_nothing_to_move_writes_no_lockfile(self):
        self.repo = Repo(
            plugins={"a": {"rev": "a0", "src": "https://github.com/o/a"}},
            flake_nodes={"u": _gh_node("o", "u", "u0")},
            flake_inputs={"u": "u"},
            observations=[{"time": ago(days=3), "tips": {"o/a@HEAD": "a0", "o/u@HEAD": "u0"}}],
        )
        mtime = os.stat(self.repo.pack).st_mtime_ns
        self.assertEqual(0, self.repo.main({"o/a@HEAD": "a0", "o/u@HEAD": "u0"}))
        self.assertEqual([], self.repo.runs)
        self.assertEqual(mtime, os.stat(self.repo.pack).st_mtime_ns)
        self.assertEqual(2, len(self.repo.observations()))

    def test_failing_dependency_is_skipped_others_move(self):
        plugins = {n: {"rev": f"{n}0", "src": f"https://github.com/o/{n}"} for n in ("gone", "bad", "ok")}
        self.repo = Repo(plugins=plugins, observations=[{"time": ago(days=3), "tips": {"o/gone@HEAD": "g1", "o/bad@HEAD": "bad1", "o/ok@HEAD": "ok1"}}])
        # o/gone no longer answers ls-remote; o/bad's compare fails (its locked rev was force-pushed away).
        self.assertEqual(0, self.repo.main({"o/bad@HEAD": "bad2", "o/ok@HEAD": "ok2"}, {("o/bad", "bad0", "bad1"): "error"}))
        self.assertEqual(["bad0", "gone0", "ok1"], [p["rev"] for _, p in sorted(self.repo.plugins().items())])

    def test_all_lookups_failing_exits_nonzero_and_writes_nothing(self):
        self.repo = Repo(
            plugins={"a": {"rev": "a0", "src": "https://github.com/o/a"}},
            observations=[{"time": ago(days=3), "tips": {"o/a@HEAD": "a1"}}],
        )
        pack, obs = self.repo.pack.read_text(), self.repo.obs.read_text()
        self.assertNotEqual(0, self.repo.main({}))
        self.assertEqual((pack, obs), (self.repo.pack.read_text(), self.repo.obs.read_text()))


class WithdrawnTest(unittest.TestCase):
    def tearDown(self):
        self.repo.close()

    def test_tips_withdrawn_upstream_are_not_pinned(self):
        plugins = {n: {"rev": f"{n}0", "src": f"https://github.com/o/{n}"} for n in ("kept", "pulled", "unseen")}
        observed = {"o/kept@HEAD": "kept1", "o/pulled@HEAD": "pulled1", "o/unseen@HEAD": "unseen1"}
        self.repo = Repo(plugins=plugins, observations=[{"time": ago(days=3), "tips": observed}])
        # pulled1 was force-pushed away: today's tip no longer contains it. o/unseen cannot be observed today.
        self.repo.main({"o/kept@HEAD": "kept2", "o/pulled@HEAD": "pulled2"}, {("o/pulled", "pulled1", "pulled2"): "diverged"})
        self.assertEqual(["kept1", "pulled0", "unseen0"], [p["rev"] for _, p in sorted(self.repo.plugins().items())])

    def test_diverged_pin_raises_a_warning(self):
        self.repo = Repo(
            plugins={"a": {"rev": "a0", "src": "https://github.com/o/a"}},
            observations=[{"time": ago(days=3), "tips": {"o/a@HEAD": "a1"}}],
        )
        err = io.StringIO()
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(err):
            pins.main(str(self.repo.root), str(self.repo.obs), NOW, lambda r, ref: "a1",
                      lambda r, b, h: "diverged" if b == "a0" else "identical", self.repo.runs.append)
        self.assertIn("::warning::", err.getvalue())

    def test_flake_skips_rev_pinned_inputs(self):
        node = _gh_node("o", "u", "u0")
        node["original"]["rev"] = "u0"
        self.repo = Repo(flake_nodes={"u": node}, flake_inputs={"u": "u"})
        self.repo.main({})
        self.assertEqual([], self.repo.ls_calls)


class LookupTest(unittest.TestCase):
    """The two network calls, with subprocess and urllib replaced."""

    def setUp(self):
        self.saved = (pins.subprocess.run, pins.urllib.request.urlopen)

    def tearDown(self):
        pins.subprocess.run, pins.urllib.request.urlopen = self.saved

    def fake_git(self, stdout="", fail=False):
        self.argv = None

        def run(argv, **kw):
            self.argv = argv
            if fail:
                raise pins.subprocess.CalledProcessError(128, argv)
            return pins.subprocess.CompletedProcess(argv, 0, stdout=stdout)

        pins.subprocess.run = run

    def test_ls_remote_reads_the_default_branch_or_a_branch(self):
        self.fake_git("abc\tHEAD\n")
        self.assertEqual("abc", pins.git_ls_remote("o/r", None))
        self.assertEqual(["git", "ls-remote", "https://github.com/o/r", "HEAD"], self.argv)
        # ls-remote matches patterns by suffix, so other refs can come back too.
        self.fake_git("123\trefs/heads/x/main\ndef\trefs/heads/main\n")
        self.assertEqual("def", pins.git_ls_remote("o/r", "main"))

    def test_ls_remote_fails_on_a_missing_ref_or_git_error(self):
        self.fake_git("")
        self.assertRaises(pins.ApiError, pins.git_ls_remote, "o/r", "gone")
        self.fake_git(fail=True)
        self.assertRaises(pins.ApiError, pins.git_ls_remote, "o/r", None)

    def test_compare_returns_the_status_and_sends_the_token(self):
        seen = {}

        def urlopen(req, timeout):
            seen["url"], seen["auth"] = req.full_url, req.get_header("Authorization")
            return io.BytesIO(b'{"status": "ahead"}')

        pins.urllib.request.urlopen = urlopen
        os.environ["GITHUB_TOKEN"] = "t0ken"
        try:
            self.assertEqual("ahead", pins.github_compare("o/r", "a", "b"))
        finally:
            del os.environ["GITHUB_TOKEN"]
        self.assertEqual(("https://api.github.com/repos/o/r/compare/a...b", "Bearer t0ken"), (seen["url"], seen["auth"]))

    def test_compare_fails_on_http_errors(self):
        def urlopen(req, timeout):
            raise pins.urllib.error.URLError("404")

        pins.urllib.request.urlopen = urlopen
        self.assertRaises(pins.ApiError, pins.github_compare, "o/r", "a", "b")

    def test_main_runs_nix_flake_lock_in_the_repo(self):
        self.repo = Repo(
            flake_nodes={"u": _gh_node("o", "u", "u0")},
            flake_inputs={"u": "u"},
            observations=[{"time": ago(days=3), "tips": {"o/u@HEAD": "u1"}}],
        )
        calls = []
        pins.subprocess.run = lambda argv, **kw: calls.append((argv, kw))
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                pins.main(str(self.repo.root), str(self.repo.obs), NOW, lambda r, ref: "u2", lambda r, b, h: "ahead")
        finally:
            self.repo.close()
        self.assertEqual([(["nix", "flake", "lock", "--override-input", "u", "github:o/u/u1"], {"cwd": str(self.repo.root), "check": True})], calls)


class EdgeTest(unittest.TestCase):
    def tearDown(self):
        self.repo.close()

    def test_non_github_plugins_are_left_alone(self):
        self.repo = Repo(plugins={"a": {"rev": "a0", "src": "https://gitlab.com/o/a"}})
        self.assertEqual(0, self.repo.main({}))
        self.assertEqual([], self.repo.ls_calls)

    def test_a_repo_used_twice_is_observed_once(self):
        self.repo = Repo(
            plugins={"a": {"rev": "a0", "src": "https://github.com/o/a"}, "a2": {"rev": "a0", "src": "https://github.com/o/a.git"}}
        )
        self.repo.main({"o/a@HEAD": "a1"})
        self.assertEqual([("o/a", None)], self.repo.ls_calls)

    def test_wrong_arguments_print_usage(self):
        self.repo = Repo()
        import subprocess

        out = subprocess.run([sys.executable, str(ROOT / "scripts/update_pins.py")], capture_output=True, text=True)
        self.assertNotEqual(0, out.returncode)
        self.assertIn("Usage:", out.stderr)


if __name__ == "__main__":
    unittest.main()
