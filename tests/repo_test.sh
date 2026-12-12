#!/usr/bin/env bash
# Static checks of flake.nix, env.sh, format.sh, and config sources.
set -u

fail=0

check() {
  local name="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    echo "ok - $name"
  else
    echo "not ok - $name"
    fail=1
  fi
}

# The overlay's `.version` attribute is a bare commit hash with no "nightly"/"dev"
# marker, so the nightly check builds the real binary and reads its --version output.
check "flake ships one nightly neovim everywhere" bash -c '
  n=$(nix eval --raw .#neovim.outPath) && d=$(nix eval --raw .#default.outPath) && [ "$n" = "$d" ] &&
  nix build .#neovim --no-link >/dev/null &&
  "$n/bin/nvim" --version | head -1 | grep -q -E "(nightly|dev)" &&
  nix eval --json .#tools.paths --apply "ps: map (p: p.outPath) ps" | grep -q -F "$n"'
check "flake tools can build treesitter parsers" bash -c '
  nix eval --json .#tools.paths --apply "ps: map (p: p.pname or p.name) ps" | grep -q tree-sitter &&
  nix eval --json .#tools.paths --apply "ps: map (p: p.pname or p.name) ps" | grep -q -E "gcc|clang"'
check "flake tools ship mise" bash -c '
  nix eval --json .#tools.paths --apply "ps: map (p: p.pname or p.name) ps" | grep -q "\"mise\""'
check "mise.json covers four systems" bash -c '
  [ "$(nix eval --impure --json --expr "builtins.attrNames (builtins.fromJSON (builtins.readFile $PWD/nix/mise.json)).sha256")" = \
    "[\"aarch64-darwin\",\"aarch64-linux\",\"x86_64-darwin\",\"x86_64-linux\"]" ]'

check "format.sh covers the tests" grep -q -E 'find .*tests' format.sh

check "env.sh links the plugin lockfile" grep -q -F '${CONFIG_DIR}/nvim/nvim-pack-lock.json' env.sh
check "config does not use vim.loop" bash -c '! grep -rn "vim\.loop" home/.config/nvim'
check "config requires modules with dots" bash -c '! grep -rnE "require\(\"my/" home/.config/nvim'

exit "$fail"
