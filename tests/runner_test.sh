#!/usr/bin/env bash
# Self-tests for tests/nvim/run.lua and test.sh.
set -u
cd "$(dirname "$0")/.." || exit 1

fail=0

NVIM="$(nix build .#neovim --no-link --print-out-paths)/bin/nvim"
T="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles-nvim-test"

# Runs the runner against a fixture dir with -u NONE, so these do not depend
# on plugins or the real config.
run_fixture() {
  XDG_CONFIG_HOME="$PWD/home/.config" XDG_DATA_HOME="$T/data" XDG_STATE_HOME="$T/state" XDG_CACHE_HOME="$T/cache" \
    "$NVIM" --cmd "luafile tests/nvim/pre.lua" -u NONE --headless -l tests/nvim/run.lua "$1" 2>&1
}

# assert_case <name> <0|nonzero> <output> <rc> [must-contain...]
assert_case() {
  local name="$1" expect="$2" out="$3" rc="$4"
  shift 4
  local pass=1
  if [ "$expect" = "0" ] && [ "$rc" -ne 0 ]; then pass=0; fi
  if [ "$expect" = "nonzero" ] && [ "$rc" -eq 0 ]; then pass=0; fi
  for pattern in "$@"; do
    printf '%s' "$out" | grep -q -F -- "$pattern" || pass=0
  done
  if [ "$pass" -eq 1 ]; then
    echo "ok - $name"
  else
    echo "not ok - $name"
    fail=1
  fi
}

# Only meaningful right after `./test.sh --clean` wiped $T (it sets
# DOTFILES_TEST_COLD): the nested run must install every plugin from nothing
# without prompting (stdin is closed, so a prompt would hang or fail). Runs
# before anything else that starts the real config, so it really is the cold
# start; the outer Neovim stage then reuses the installed plugins.
if [ -n "${DOTFILES_TEST_COLD:-}" ]; then
  out=$(DOTFILES_TEST_SH_NESTED=1 timeout 600 ./test.sh </dev/null 2>&1); rc=$?
  assert_case "cold start installs plugins without prompting" 0 "$out" "$rc"
else
  echo "skip - cold start installs plugins without prompting"
fi

# Needs no network: an empty data dir plus GIT_ALLOW_PROTOCOL=none makes git
# refuse every clone, and startup must surface that as a prompt-free failure.
# A failed install rewrites the lockfile, so the child gets its own config dir
# (symlinks to the repo's config, a *copy* of the lockfile), never the repo's.
tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/nvim-offline-test.XXXXXX")
mkdir -p "$tmpdir/cfg/nvim"
ln -s "$PWD/home/.config/nvim/init.lua" "$tmpdir/cfg/nvim/init.lua"
ln -s "$PWD/home/.config/nvim/lua" "$tmpdir/cfg/nvim/lua"
[ -f home/.config/nvim/nvim-pack-lock.json ] &&
  cp home/.config/nvim/nvim-pack-lock.json "$tmpdir/cfg/nvim/nvim-pack-lock.json"
lock_before=$(git status --porcelain home/.config/nvim/nvim-pack-lock.json)
out=$(XDG_CONFIG_HOME="$tmpdir/cfg" XDG_DATA_HOME="$tmpdir/data" XDG_STATE_HOME="$tmpdir/state" \
  XDG_CACHE_HOME="$tmpdir/cache" GIT_ALLOW_PROTOCOL=none timeout 120 \
  "$NVIM" --cmd "luafile tests/nvim/pre.lua" -u "$tmpdir/cfg/nvim/init.lua" --headless \
  -l tests/nvim/run.lua tests/nvim 2>&1); rc=$?
lock_after=$(git status --porcelain home/.config/nvim/nvim-pack-lock.json)
if [ "$rc" -ne 0 ] && [ "$rc" -ne 124 ] && [ -n "$out" ] && [ "$lock_before" = "$lock_after" ]; then
  echo "ok - cold start fails fast when plugins cannot be fetched"
else
  echo "not ok - cold start fails fast when plugins cannot be fetched (rc=$rc)"
  fail=1
fi
rm -rf "$tmpdir"

out=$(run_fixture tests/nvim/fixtures/runner/pass); rc=$?
assert_case "runner exits zero when all tests pass" 0 "$out" "$rc" "2 passed, 0 failed"

out=$(run_fixture tests/nvim/fixtures/runner/fail); rc=$?
assert_case "runner exits non-zero on a failing test" nonzero "$out" "$rc" "not ok - eq fails"

out=$(run_fixture tests/nvim/fixtures/runner/throw); rc=$?
assert_case "runner counts a thrown error as a failure and continues" nonzero "$out" "$rc" "not ok - throws" "ok - after throw passes"

out=$(run_fixture tests/nvim/fixtures/runner/cwd); rc=$?
assert_case "runner restores cwd between tests" nonzero "$out" "$rc" "ok - cwd is back at the start directory"

out=$(run_fixture tests/nvim/fixtures/runner/empty); rc=$?
assert_case "runner fails when no tests ran" nonzero "$out" "$rc"

out=$(run_fixture tests/nvim/fixtures/runner/broken); rc=$?
assert_case "runner fails when a test file cannot load" nonzero "$out" "$rc" "x_test.lua"

# A temp copy of the pass fixture with a mis-indented line must fail `stylua --check`.
tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/runner-fmt-test.XXXXXX")
cp tests/nvim/fixtures/runner/pass/a_test.lua "$tmpdir/a_test.lua"
printf '\n    ok(true)\n' >>"$tmpdir/a_test.lua"
if "${STYLUA:-stylua}" --check "$tmpdir" >/dev/null 2>&1; then
  echo "not ok - unformatted lua fails the check"
  fail=1
else
  echo "ok - unformatted lua fails the check"
fi
rm -rf "$tmpdir"

# ./test.sh itself must still surface test results when stylua fails. This
# always really invokes ./test.sh; DOTFILES_TEST_SH_NESTED tells that nested
# invocation to skip only its own stage running this script, so it doesn't
# recurse further while still running stylua, repo_test.sh and the Neovim
# tests for real.
out=$(DOTFILES_TEST_SH_NESTED=1 STYLUA="false" ./test.sh 2>&1); rc=$?
assert_case "a format failure does not hide test results" nonzero "$out" "$rc" "passed,"

exit "$fail"
