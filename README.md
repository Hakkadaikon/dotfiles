# Dotfiles
## Overview
Build my castle quickly.

## Neovim
Plugins are managed by the built-in `vim.pack`, pinned in
`home/.config/nvim/nvim-pack-lock.json`.

```
Run checks:            ./test.sh            (./test.sh --clean for a cold start)
Update Neovim nightly: nix flake update neovim-nightly-overlay && ./env.sh install
Update plugins:        :lua vim.pack.update()   then commit nvim-pack-lock.json
```

After pulling, re-run `./env.sh setup` so `~/.config/nvim/nvim-pack-lock.json`
is linked; otherwise the first start installs unpinned plugin revisions.

Treesitter parsers and LSP servers install automatically on first interactive
start (needs network). Leftovers from the old lazy.nvim setup
(`~/.local/share/nvim/lazy/`, `~/.config/nvim/lazy-lock.json`) can be deleted.

## Usage
### Install dependencies
Tools (neovim, wezterm, stylua, shfmt) are installed via Nix from `flake.nix`.
The first run installs Nix itself with the
[Determinate Systems installer](https://github.com/DeterminateSystems/nix-installer);
open a new shell afterward and run it again to install the tools.
```shell
./env.sh install
```

### Setup
```shell
./env.sh setup
```

### Register MCP servers
```shell
./env.sh mcp
```

### Cleanup 
```shell
./env.sh cleanup 
```

### Check
```shell
./env.sh check
```

## Claude Code
`home/.claude/settings.json` enables the bash sandbox with `failIfUnavailable: true`,
so Claude Code fails to start if the sandbox backend is unavailable.

- **Linux / WSL**: requires `bwrap` (bubblewrap) and `socat`.
  ```shell
  sudo apt install bubblewrap socat
  ```
- **macOS**: uses the built-in Seatbelt (`sandbox-exec`); no install needed.
