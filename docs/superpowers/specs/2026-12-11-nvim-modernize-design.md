# Neovim config modernization — design

Date: 2026-12-11

## Intent

Move the Neovim setup in this repo to the state a current Neovim user would
call ideal: run the latest nightly, lean on built-in features instead of
plugins wherever the built-in fully covers the job, replace unmaintained Vim
plugins with maintained successors, remove deprecated API use, and put the
config under automated tests and formatting so that future nightly bumps show
breakage immediately.

## Goals

- `nvim` installed from this flake is the latest nightly, pinned by `flake.lock`.
- Startup produces no errors and no deprecation warnings.
- Plugins are managed by the built-in `vim.pack`; the lockfile is version-controlled.
- LSP uses `vim.lsp.config` / `vim.lsp.enable`; completion and snippets are built-in.
- Old Vim plugins are replaced (table below).
- Known bugs in the current config are fixed (list below).
- A test suite, written test-first, covers the config. One command runs format check + tests.

## Non-goals

- CI (GitHub Actions). The repo has none; not requested.
- Managing plugins or LSP servers through Nix. mason stays as the server installer.
- Changing the user's custom key layout (`gh`, `gf`, `qd`, `tt`, `<C-e>`, ...).
  Keys stay; only what they call is updated.
- Touching `home/.vimrc`.

## Anti-goals

- Losing a capability the user has today without naming it in this document.
- Tests that only pass on this machine's existing plugin/data directory.
- Tests that restate the config line by line (they must check behavior or a
  stated requirement, not mirror the source).

## Constraints

- Nix flake (`nixpkgs-26.05-darwin` input stays) on Linux and macOS.
- `env.sh setup` symlinks listed paths into `$HOME`; anything new under
  `~/.config/nvim` that must be tracked has to be added to its `FILES` list.
- Formatting is stylua, configured through `.editorconfig` (2 spaces).
- Nightly APIs move. Verify every API against the installed nightly's `:help`
  before using it; do not trust memory or this document over the runtime docs.

## Approaches

1. **Lean on built-ins (chosen).** nightly via `neovim-nightly-overlay`,
   `vim.pack`, `vim.lsp.config`, built-in completion, dependency-free tests run
   by `nvim -l`. Fewest plugins; simplest. Cost: plainer completion UI, direct
   exposure to nightly API changes.
2. **Keep lazy.nvim, add blink.cmp.** Richer completion UI and lazy loading.
   Rejected by the user: the config loads everything eagerly, so lazy.nvim's
   strength is unused, and it keeps more third-party code.
3. **Plugins through Nix.** Best reproducibility, but conflicts with mason and
   means a full rewrite. Rejected as out of proportion.

The user picked approach 1.

## What was decided

### Nightly

Add `neovim-nightly-overlay` (nix-community) as a flake input and use its
package in place of `pkgs.neovim` in both `tools` and `packages.default/neovim`.
"Update to latest" afterwards is `nix flake update neovim-nightly-overlay` and
re-running `./env.sh install`.

### Plugins (builder's call unless marked "user")

| Today | After | Why |
|---|---|---|
| lazy.nvim | built-in `vim.pack` | user's choice (approach 1) |
| nvim-cmp, cmp-nvim-lsp | built-in completion (`vim.lsp.completion.enable` with autotrigger, `'autocomplete'`, `'completeopt'`) | approach 1 |
| vim-vsnip | built-in `vim.snippet` | approach 1 |
| nvim-lspconfig | keep (as the source of `lsp/*.lua` server defaults only) | recommended use today |
| mason.nvim, mason-lspconfig.nvim | keep, move to `mason-org/*` and the v2 API: `ensure_installed` only, `automatic_enable = false`, no `handlers` | upstream moved; `handlers` no longer exists |
| nerdcommenter | built-in `gc` / `gcc` | built-in since 0.10 |
| vim-highlightedyank | `TextYankPost` autocmd + `vim.hl.on_yank` | built-in |
| vim-bracketed-paste | remove | built-in |
| vim-smartword | remove | installed but never mapped, so it does nothing today |
| vim-terraform | remove | runtime ships terraform filetype/syntax; terraformls gives formatting |
| spelunker.vim | built-in `'spell'` with `spelllang=en,cjk`, `spelloptions=camel` | built-in covers camelCase and skips Japanese |
| vim-smartinput | mini.pairs | maintained successor |
| vim-gitgutter | gitsigns.nvim | maintained successor |
| vim-startify | mini.starter (`sa` opens it) | maintained successor |
| (none) | nvim-treesitter (`main` branch) for parser installs + `vim.treesitter.start()` per filetype | treemonkey and nvim_context_vt already depend on parsers that are not installed today |
| tokyonight, vfiler.vim, vim-fugitive, diffview.nvim, vim-quickrun, vim-edgemotion, copilot.vim, telescope.nvim + plenary, treemonkey, nvim_context_vt, overlook, tiny-inline-diagnostic, tiny-code-action | keep | maintained or no better replacement |
| vim-slumlord | keep | unmaintained but no successor; flagged to the user |

Before adopting any "After" entry, confirm the repository is alive (not
archived) and works on the installed nightly. If one is not, pick the closest
maintained equivalent and record the substitution in the final report.

User-visible capability changes that follow from the table:
- Comment keys change from nerdcommenter's `<leader>c…` to `gc` / `gcc`.
- Completion menu is the built-in popup menu (no ghost text). `<C-n>`,
  `<C-p>`, `<C-e>` (cancel) are built-in defaults. `<C-l>` to trigger stays.
  The built-in `<CR>` always inserts a newline (verified on
  0.14.0-nightly+8a7d6a8), so the config maps insert-mode `<CR>` to keep the
  old behavior: menu open → accept the selected item, or the first item when
  none is selected; menu closed → normal newline, delegated to mini.pairs so
  its bracket handling still applies.
- Spell marking comes from built-in `'spell'` instead of spelunker.
- Start screen looks different (mini.starter).
- Git hunk keys: gitsigns ships no default maps, so the gitgutter defaults are
  re-created on gitsigns: `]c` / `[c` (next/previous hunk), `<leader>hp`
  (preview), `<leader>hs` (stage), `<leader>hu` (undo/reset hunk), and the
  `ic` / `ac` hunk text objects where gitsigns offers an equivalent.
- Dropped without replacement (the config never referenced them, builder's
  assumption is that they are unused — the user confirms or corrects this when
  approving): startify sessions (`:SSave` / `:SLoad`), spelunker's `Z*` keys
  (built-in `z=`, `]s`, `[s`, `zg` take over), the `:Terraform` command.

### Config

- Keep the module layout `lua/my/*.lua` and `lua/my/lib/*.lua`.
- `nvim-pack-lock.json` lives in `home/.config/nvim/` and is added to
  `env.sh` `FILES`.
- Drop options that only restate Neovim defaults.
- Replace `vim.cmd([[...]])` blocks with Lua API calls. Remove the dead
  commented-out document-highlight autocmds.
- `vim.diagnostic.config({ virtual_text = false })` so tiny-inline-diagnostic
  is the only inline display.
- Deprecated calls to replace: `vim.loop`, `vim.diagnostic.goto_next/prev`,
  `require("lspconfig")[x].setup`, mason-lspconfig `handlers`, and anything
  else the nightly reports.
- Server-specific settings (clangd, intelephense, denols) are preserved in the
  new `vim.lsp.config` form. Server list stays: rust_analyzer, gopls, vimls,
  lua_ls, jdtls, terraformls, clangd, intelephense, denols.
- One server list drives both `vim.lsp.enable(list)` (called explicitly by the
  config, independent of what mason has installed) and mason-lspconfig's
  `ensure_installed`.
- Automatic installs (mason `ensure_installed`, treesitter parsers) are skipped
  when Neovim has no UI attached (`#vim.api.nvim_list_uis() == 0`). This is a
  rule of the config, not a test switch: a headless run has nobody to install
  for, and it keeps tests fast and offline-safe after plugins are fetched.
- Treesitter start is guarded so a missing parser is silent, not an error.
- `flake.nix` `tools` gains what nvim-treesitter `main` needs to build parsers
  (tree-sitter CLI and a C compiler), if the nightly docs/README confirm they
  are required.

### Bugs to fix

- `lib/mapset.lua`: the whole `mapset_with_mode` definition is duplicated;
  `mapset.s` maps mode `"x"` instead of `"s"`.
- `lib/tiny_code.lua`, `lib/vfiler.lua`: `M = {}` leaks a global.
- `tabstop.lua`: the table is keyed by file extension (`py`, `rs`, `js`, `ts`,
  `rb`, `h`, `hpp`, ...) but looked up by filetype, so those rows never match
  (JavaScript gets 4 instead of the intended 2). Re-key by real filetype names,
  keeping the intended widths.
- Insert-mode maps `tn`, `ts`, `tv`, `td`: they fire while typing ordinary
  words and their right-hand sides are malformed (`:<ESC>tabnew<CR>`). Remove
  the insert-mode variants; keep the normal-mode ones.
- `<C-c>` (QuickRun cleanup) lacks `expr`, so the function's return value is
  thrown away and `<C-c>` does nothing when no session runs. Make it an expr
  map: sweep and return nothing while running, pass `<C-c>` through otherwise.
- `ts` says "Split tab" but runs `:vsplit`, `tv` says "Vsplit" but runs
  `:split`. Keep the behavior, fix the descriptions.

### Tests and formatting

- Tests are plain Lua run by the nightly itself (`nvim -l`), no test framework
  dependency. A failing assertion makes the process exit non-zero.
- Tests run against the repo's config (not `~/.config`) and an isolated data
  directory, so a clean checkout can run them (first run needs network to
  install plugins from the lockfile).
- Written test-first: each test is seen failing before the change that makes
  it pass.
- What they must establish:
  - startup completes with no error message and no deprecation warning;
  - every plugin in the "After" column is installed and loadable, and every
    removed plugin is absent;
  - the listed LSP servers are enabled (`vim.lsp.is_enabled`) with the
    preserved server settings visible in `vim.lsp.config[name]`; no server
    binary is installed or started by the tests;
  - every documented keymap exists in its mode, and the removed insert-mode
    maps do not;
  - indentation per filetype matches the table (including the previously
    broken rows);
  - `mapset` maps the mode it names; `favorite_buffer` register/jump works;
  - yank highlight, completion, spell and diagnostic settings are in effect.
- One entry point (`./test.sh`) runs `stylua --check` and the tests.
  `format.sh` keeps formatting and also covers the test files.
- README gets the test command and the nightly-update command.

## Left to the builder

- Exact file layout of tests and the runner.
- Which options count as "restating defaults".
- mini.starter contents; gitsigns settings (defaults are fine).
- Which treesitter parsers to install (at least the languages in the LSP
  server list plus lua, vim, markdown, bash, fish).
- Commit granularity.
