#!/usr/bin/env bash
# Self-tests for tests/nvim/run.lua and test.sh.
set -u
cd "$(dirname "$0")/.." || exit 1

fail=0

NVIM="$(nix build .#neovim --no-link --print-out-paths)/bin/nvim"
T="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles-nvim-test"

# macOS has no `timeout` (coreutils installs it as `gtimeout`); without
# either, run the command with no time limit.
TIMEOUT_BIN=$(command -v timeout || command -v gtimeout || true)
with_timeout() {
  if [ -n "$TIMEOUT_BIN" ]; then "$TIMEOUT_BIN" "$@"; else shift; "$@"; fi
}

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
  out=$(DOTFILES_TEST_SH_NESTED=1 with_timeout 600 ./test.sh </dev/null 2>&1); rc=$?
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
  XDG_CACHE_HOME="$tmpdir/cache" GIT_ALLOW_PROTOCOL=none with_timeout 120 \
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

# Guard, not red-first: nothing in the config references stdpath("data") .. "/lazy"
# any more, so a leftover lazy.nvim checkout sitting there must stay inert. The
# fake plugin's init.lua would error if anything loaded it. A failed/updated
# install rewrites the lockfile, so this gets its own config dir too (symlinks
# to the repo's config, a *copy* of the lockfile, never the repo's).
# Needs the outer suite's installed plugins ($T/data/nvim/site); on a machine
# that has not run the Neovim stage yet the symlink below would dangle.
if [ -d "$T/data/nvim/site" ]; then
  tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/nvim-leftover-lazy-cfg.XXXXXX")
  mkdir -p "$tmpdir/nvim"
  ln -s "$PWD/home/.config/nvim/init.lua" "$tmpdir/nvim/init.lua"
  ln -s "$PWD/home/.config/nvim/lua" "$tmpdir/nvim/lua"
  [ -f home/.config/nvim/nvim-pack-lock.json ] &&
    cp home/.config/nvim/nvim-pack-lock.json "$tmpdir/nvim/nvim-pack-lock.json"
  datadir=$(mktemp -d "${TMPDIR:-/tmp}/nvim-leftover-lazy-data.XXXXXX")
  mkdir -p "$datadir/nvim/lazy/lazy.nvim/lua/lazy"
  printf 'error("old lazy loaded")\n' >"$datadir/nvim/lazy/lazy.nvim/lua/lazy/init.lua"
  # A symlink of the already-installed site dir, so vim.pack sees every plugin
  # already there and never touches the network or the lockfile.
  ln -s "$T/data/nvim/site" "$datadir/nvim/site"
  # No .lua suffix: BSD mktemp needs the X's last, and -l loads any extension.
  script=$(mktemp "${TMPDIR:-/tmp}/nvim-leftover-lazy-script.XXXXXX")
  cat >"$script" <<'LUA'
local has_lazy = false
for _, p in ipairs(vim.opt.rtp:get()) do
  if p:find("/lazy/", 1, true) then
    has_lazy = true
    break
  end
end
io.write("ERRMSG=" .. vim.v.errmsg .. "\n")
io.write("HASLAZY=" .. tostring(has_lazy) .. "\n")
LUA
  lock_before=$(git status --porcelain home/.config/nvim/nvim-pack-lock.json)
  out=$(XDG_CONFIG_HOME="$tmpdir" XDG_DATA_HOME="$datadir" XDG_STATE_HOME="$T/state" XDG_CACHE_HOME="$T/cache" \
    with_timeout 60 "$NVIM" --cmd "luafile tests/nvim/pre.lua" -u "$tmpdir/nvim/init.lua" --headless \
    -l "$script" 2>&1); rc=$?
  lock_after=$(git status --porcelain home/.config/nvim/nvim-pack-lock.json)
  rm -rf "$tmpdir" "$datadir" "$script"
  if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q '^ERRMSG=$' && printf '%s' "$out" | grep -q '^HASLAZY=false$' &&
    [ "$lock_before" = "$lock_after" ]; then
    echo "ok - leftover lazy.nvim data is ignored"
  else
    echo "not ok - leftover lazy.nvim data is ignored (rc=$rc): $out"
    fail=1
  fi
else
  echo "skip - leftover lazy.nvim data is ignored"
fi

out=$(run_fixture tests/nvim/fixtures/runner/pass); rc=$?
assert_case "runner exits zero when all tests pass" 0 "$out" "$rc" "3 passed, 0 failed" "ok - no external language server was started"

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
