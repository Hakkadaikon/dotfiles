#!/usr/bin/env bash
# One entry point: stylua check, tests/repo_test.sh, tests/renovate_test.sh,
# tests/pins_test.py, tests/runner_test.sh, the Neovim tests. Exits non-zero if
# any stage fails; always runs them all.
# `--clean` wipes the isolated test directories first.
set -u

REPO="$(cd "$(dirname "$0")" && pwd)"
cd "$REPO" || exit 1

STYLUA="${STYLUA:-stylua}"
NVIM="$(nix build .#neovim --no-link --print-out-paths)/bin/nvim"
T="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles-nvim-test"

if [ "${1:-}" = "--clean" ]; then
  rm -rf "$T"
  # Tells tests/runner_test.sh that $T was just wiped, so its nested ./test.sh
  # run really exercises the cold start (plugin install from nothing).
  export DOTFILES_TEST_COLD=1
fi

status=0

find home/.config tests -type f -name "*.lua" -not -path "*/fixtures/runner/broken/*" -print0 |
  xargs -0 "$STYLUA" --check
[ $? -eq 0 ] || status=1

bash tests/repo_test.sh
[ $? -eq 0 ] || status=1

bash tests/renovate_test.sh
[ $? -eq 0 ] || status=1

python3 -m unittest tests/pins_test.py 2>&1
[ $? -eq 0 ] || status=1

# tests/runner_test.sh's own self-tests invoke this script recursively (to
# verify a format failure still surfaces test results). That nested
# invocation sets DOTFILES_TEST_SH_NESTED, so this stage is skipped only
# then; stylua, repo_test.sh and the Neovim tests still run and still count
# toward the nested run's exit status.
if [ -z "${DOTFILES_TEST_SH_NESTED:-}" ]; then
  bash tests/runner_test.sh
  [ $? -eq 0 ] || status=1
fi

XDG_CONFIG_HOME="$REPO/home/.config" XDG_DATA_HOME="$T/data" XDG_STATE_HOME="$T/state" XDG_CACHE_HOME="$T/cache" \
  "$NVIM" --cmd "luafile tests/nvim/pre.lua" -u home/.config/nvim/init.lua --headless -l tests/nvim/run.lua tests/nvim
[ $? -eq 0 ] || status=1

exit "$status"
