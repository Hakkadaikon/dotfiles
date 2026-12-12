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

# Every server lsp.lua enables needs the mise tool that provides its binary.
check "mise installs every enabled language server" bash -c '
  declare -A tool=(
    [rust_analyzer]=rust-analyzer [gopls]="\"go:golang.org/x/tools/gopls\"" [vimls]="\"npm:vim-language-server\""
    [lua_ls]=lua-language-server [terraformls]=terraform-ls [clangd]="\"github:clangd/clangd\""
    [intelephense]="\"npm:intelephense\"" [bashls]="\"npm:bash-language-server\""
    [tsc]="\"npm:typescript\"" [ty]=ty [ruff]=ruff [fish_lsp]="\"npm:fish-lsp\"" [marksman]=marksman
    [jsonls]="\"npm:vscode-langservers-extracted\"" [yamlls]="\"npm:yaml-language-server\"" [tombi]=tombi
  )
  servers=$(sed -n "/^mylsp.servers = {/,/^}/p" home/.config/nvim/lua/my/lsp.lua | grep -o "\"[a-z_]*\"" | tr -d "\"")
  [ -n "$servers" ] && for s in $servers; do
    # nixd ships no release binaries, so the flake provides it.
    [ "$s" = nixd ] && { grep -q "pkgs.nixd$" flake.nix || exit 1; continue; }
    [ -n "${tool[$s]:-}" ] && grep -q -E "^${tool[$s]//./\\.} = \"[^\"]+\"" home/.config/mise/config.toml || exit 1
  done'
check "env.sh links the mise config and fish activation" bash -c '
  grep -q -F "\${CONFIG_DIR}/mise/config.toml" env.sh && grep -q -F "\${CONFIG_DIR}/fish/conf.d/mise.fish" env.sh'
# install runs before setup links ~/.config/mise, so it must read the repo's file.
check "env.sh installs mise tools from the repo config" \
  grep -q -F 'MISE_GLOBAL_CONFIG_FILE="${DOTFILES_HOME_DIR}/${CONFIG_DIR}/mise/config.toml" mise install' env.sh

check "format.sh covers the tests" grep -q -E 'find .*tests' format.sh

check "env.sh links the plugin lockfile" grep -q -F '${CONFIG_DIR}/nvim/nvim-pack-lock.json' env.sh
check "config does not use vim.loop" bash -c '! grep -rn "vim\.loop" home/.config/nvim'
check "config requires modules with dots" bash -c '! grep -rnE "require\(\"my/" home/.config/nvim'

exit "$fail"
