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

out=$(run_fixture tests/nvim/fixtures/runner/pass); rc=$?
assert_case "runner exits zero when all tests pass" 0 "$out" "$rc" "2 passed, 0 failed"

out=$(run_fixture tests/nvim/fixtures/runner/fail); rc=$?
assert_case "runner exits non-zero on a failing test" nonzero "$out" "$rc" "not ok - eq fails"

out=$(run_fixture tests/nvim/fixtures/runner/throw); rc=$?
assert_case "runner counts a thrown error as a failure and continues" nonzero "$out" "$rc" "not ok - throws" "ok - after throw passes"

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

# ./test.sh itself must still surface test results when stylua fails. Guarded
# against recursion: test.sh exports DOTFILES_TEST_SH_NESTED before running
# this script as its own stage 3, so that nested run skips this one case
# instead of invoking ./test.sh again.
if [ -n "${DOTFILES_TEST_SH_NESTED:-}" ]; then
  echo "ok - a format failure does not hide test results"
else
  out=$(STYLUA="false" ./test.sh 2>&1); rc=$?
  assert_case "a format failure does not hide test results" nonzero "$out" "$rc" "passed,"
fi

exit "$fail"
