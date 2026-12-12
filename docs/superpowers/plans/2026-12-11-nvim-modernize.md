# Neovim Config Modernization Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Run the latest nightly Neovim from this flake with a config that uses built-in plugin management, LSP, completion and snippets, replaces old Vim plugins, fixes the known bugs, and is covered by tests written first.

**Architecture:** `flake.nix` takes Neovim from `neovim-nightly-overlay`. The config keeps its `lua/my/*.lua` layout; `my/plugins.lua` (built-in `vim.pack`) replaces `my/lazy.lua`. Tests are plain Lua run by the nightly itself against the repo's config with isolated data directories; `./test.sh` runs format check, static repo checks and the Neovim tests.

**Tech Stack:** Nix flakes, Neovim nightly (verified on `v0.14.0-nightly+8a7d6a8`), Lua, stylua, bash.

**Spec:** `docs/superpowers/specs/2026-12-11-nvim-modernize-design.md`

## Global Constraints

- Verify every Neovim API against the installed nightly's `:help` before using it. Do not trust memory or this plan over the runtime docs.
- Startup must produce no error message and no deprecation warning.
- No `vim.loop`, `vim.diagnostic.goto_next/prev`, `require("lspconfig")[x].setup`, or mason-lspconfig `handlers`.
- Keep the module layout `lua/my/*.lua`, `lua/my/lib/*.lua`. Require modules with dots (`my.lib.mapset`).
- The user's key layout stays. Only what a key calls may change.
- Formatting: stylua via `.editorconfig` (2 spaces). `stylua --check` must pass on `home/.config` and `tests`.
- Tests never read or write `~/.config/nvim` or `~/.local/share/nvim`, never install or start an LSP server, and never restate the config line by line: each asserts an observable behavior.
- Automatic installs (mason servers, treesitter parsers) run only when a UI is attached: `#vim.api.nvim_list_uis() > 0`.
- Before adopting a plugin, confirm its repository is not archived and it loads on the nightly. If not, use the closest maintained equivalent and note the substitution in the task report.
- Commit messages: Conventional Commits, ending with the `Co-Authored-By` line the session provides.
- Do not run `./env.sh install` or change the user's Nix profile. The nightly binary for tests comes from `nix build .#neovim`.

## Review Focus

1. **Real terminal start.** In a real TUI session `#vim.api.nvim_list_uis()` must already be non-zero while `init.lua` runs, or mason and parser installs never happen for the user. → Task 3 Step 7 checks it in a pty.
2. **Lockfile through the symlink.** `env.sh` links `~/.config/nvim/nvim-pack-lock.json` into the repo; a plugin update must write through the link, not replace it with a regular file. → Task 3 test `lockfile symlink survives a lock write`.
3. **Opening a directory** (`nvim .`, or `:e some/dir`) must not raise errors now that the plugin set changed. → Task 5 test `opening a directory raises no error`.
4. **Asynchronous attach.** gitsigns attaches to a buffer asynchronously; a user pressing `]c` right after opening a file is the same race the test faces. → Task 5's hunk-key test waits with `vim.wait` on the buffer-local map instead of sleeping, and the non-git test waits the same bounded time before asserting absence.
5. **Machine with the old setup.** `~/.local/share/nvim/lazy/` and `~/.config/nvim/lazy-lock.json` remain on the user's machine and must not be loaded or break startup. → Task 7 Step 3 starts the new config against a data directory that contains a fake `lazy/` tree and asserts startup is clean and nothing under `lazy/` is on `runtimepath`.

---

## File Structure

| Path | Responsibility |
|---|---|
| `flake.nix` | nightly Neovim everywhere; `tree-sitter` CLI and a C compiler in `tools` |
| `test.sh` | one entry point: stylua check, `tests/repo_test.sh`, `tests/runner_test.sh`, Neovim tests. `--clean` wipes the isolated directories first |
| `format.sh` | also formats `tests` |
| `env.sh` | `FILES` gains `${CONFIG_DIR}/nvim/nvim-pack-lock.json` |
| `tests/nvim/run.lua` | test runner (collects, runs, reports, exit code) |
| `tests/nvim/pre.lua` | loaded with `--cmd` before the config: records `vim.deprecate` calls |
| `tests/nvim/fixtures/` | spies and fake-UI scripts for child processes; broken test files for runner self-tests |
| `tests/nvim/*_test.lua` | Neovim tests, one file per task area |
| `tests/runner_test.sh` | runner and `test.sh` self-tests |
| `tests/repo_test.sh` | static checks of `flake.nix`, `env.sh`, `format.sh`, and config sources |
| `home/.config/nvim/nvim-pack-lock.json` | `vim.pack` lockfile (generated, committed) |
| `home/.config/nvim/lua/my/plugins.lua` | plugin specs and `vim.pack.add` (replaces `lazy.lua`, which is deleted) |
| `home/.config/nvim/lua/my/lsp.lua` | server list, server settings, mason, diagnostics config, LspAttach |
| `home/.config/nvim/lua/my/completion.lua` | completion options, `<C-l>`, `<CR>` behavior, mini.pairs |
| `home/.config/nvim/lua/my/treesitter.lua` | parser list, guarded start, guarded install |
| `home/.config/nvim/lua/my/git.lua` | gitsigns setup and hunk keys |
| existing `my/*.lua`, `my/lib/*.lua` | same responsibilities as today |

## Test harness contract (defined in Task 2, used by every later task)

Invocation (what `test.sh` runs):

```sh
XDG_CONFIG_HOME="$REPO/home/.config" XDG_DATA_HOME="$T/data" XDG_STATE_HOME="$T/state" XDG_CACHE_HOME="$T/cache" \
  "$NVIM" --cmd "luafile tests/nvim/pre.lua" -u home/.config/nvim/init.lua --headless -l tests/nvim/run.lua tests/nvim
```

with `T="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles-nvim-test"` and `NVIM="$(nix build .#neovim --no-link --print-out-paths)/bin/nvim"`.
`-u … -l` loads the config and fires `VimEnter` before the script runs (verified on the nightly).

Globals available inside `*_test.lua`:

- `test(name: string, fn: fun())` — registers a test.
- `eq(expected, actual, msg?: string)` — deep equality (`vim.deep_equal`); error shows both values via `vim.inspect`.
- `ok(cond, msg?: string)` — truthiness.
- `feed(keys: string)` — `vim.api.nvim_feedkeys(vim.keycode(keys), "xt", false)`.
- `startup` — `{ errmsg: string, messages: string }` captured by `run.lua` before any test runs.
- `deprecations` — list of names passed to `vim.deprecate` since process start (filled by `pre.lua`).
- `child(cmd_files: string[], script: string) -> table` — starts a second Neovim with the same environment and config, each `cmd_files` entry loaded via `--cmd "luafile …"`, runs `script` with `-l`, and returns its stdout decoded as JSON.
- `repo` — absolute path of the repository root.
- `lsp_spawns` — command lines of every external language server process the session spawned (filled by `pre.lua`, which also disables Copilot for the session). After the last test the runner adds one result line, `no external language server was started`, that fails when the list is not empty.

Before the first test (after all test files are loaded) and between tests the runner wipes all buffers except one empty one, closes extra windows and tabs, leaves insert mode, and changes directory back to the repository root.

Output: one line per test, `ok - <name>` or `not ok - <name>: <error>`, then `<passed> passed, <failed> failed`. Exit 0 only when at least one test ran and none failed.

---

### Task 1: Nightly Neovim and build tools in the flake

**Files:**
- Modify: `flake.nix`
- Modify: `flake.lock` (generated)
- Create: `tests/repo_test.sh`

**Interfaces:**
- Produces: `nix build .#neovim --no-link --print-out-paths` yields the nightly; `tests/repo_test.sh` is a bash script that prints `ok - <name>` / `not ok - <name>` per check and exits non-zero if any check fails. Later tasks append checks to it using its `check <name> <command…>` helper.

- [ ] **Step 1: Write the failing checks** in `tests/repo_test.sh` (executable, `set -u`, run from the repo root):

```bash
check "flake ships one nightly neovim everywhere" bash -c '
  n=$(nix eval --raw .#neovim.outPath) && d=$(nix eval --raw .#default.outPath) && [ "$n" = "$d" ] &&
  nix eval --raw .#neovim.version | grep -q -E "(nightly|dev)" &&
  nix eval --json .#tools.paths --apply "ps: map (p: p.outPath) ps" | grep -q -F "$n"'
check "flake tools can build treesitter parsers" bash -c '
  nix eval --json .#tools.paths --apply "ps: map (p: p.pname or p.name) ps" | grep -q tree-sitter &&
  nix eval --json .#tools.paths --apply "ps: map (p: p.pname or p.name) ps" | grep -q -E "gcc|clang"'
```

`check` runs the command, prints the result line, and records failure.

- [ ] **Step 2: Run to verify both fail**

Run: `bash tests/repo_test.sh`
Expected: two `not ok` lines, exit 1 (the version is stable `0.12.x`; `tools` has no tree-sitter).

- [ ] **Step 3: Change `flake.nix`**

Add input `neovim-nightly-overlay.url = "github:nix-community/neovim-nightly-overlay";`. Bind `neovim = neovim-nightly-overlay.packages.${system}.default;` and use it for `packages.default`, `packages.neovim` and in `tools` in place of `pkgs.neovim`. Add `pkgs.tree-sitter` and `pkgs.stdenv.cc` to `tools`. Run `nix flake lock`. If the version/pname attribute names differ from what the checks query, adjust the checks to the real attribute names, keeping their meaning.

- [ ] **Step 4: Run to verify both pass**

Run: `bash tests/repo_test.sh`
Expected: two `ok` lines, exit 0. Also `$(nix build .#neovim --no-link --print-out-paths)/bin/nvim --version | head -1` prints a `-nightly` or `-dev` version.

- [ ] **Step 5: Commit**

`build(nix): take neovim from the nightly overlay and add parser build tools`

---

### Task 2: Test runner and `./test.sh`

**Files:**
- Create: `tests/nvim/run.lua`, `tests/nvim/pre.lua`, `test.sh`, `tests/runner_test.sh`
- Create: `tests/nvim/fixtures/runner/{pass,fail,throw,empty,broken}/…` (tiny test directories for self-tests)
- Create: `tests/nvim/harness_test.lua`
- Modify: `format.sh`, `tests/repo_test.sh`

**Interfaces:**
- Consumes: Task 1's `nix build .#neovim`, `check` helper.
- Produces: the harness contract above, exactly. `./test.sh [--clean]` exits non-zero if stylua, `tests/repo_test.sh`, `tests/runner_test.sh` or the Neovim tests fail, and always runs all four.

- [ ] **Step 1: Write the failing self-tests** in `tests/runner_test.sh`. Each case runs the runner against a fixture directory (with `-u NONE` instead of the config, so these do not depend on plugins) and asserts on exit code and output:

| Test name | Fixture | Assert |
|---|---|---|
| `runner exits zero when all tests pass` | `pass/` (2 passing tests) | exit 0; output contains `2 passed, 0 failed` |
| `runner exits non-zero on a failing test` | `fail/` (1 pass, 1 `eq(1, 2)`) | exit ≠ 0; output contains `not ok - ` + the failing test's name |
| `runner counts a thrown error as a failure and continues` | `throw/` (first test calls `error("boom")`, second passes) | exit ≠ 0; output contains `not ok` for the first and `ok - ` for the second |
| `runner fails when no tests ran` | `empty/` (no `*_test.lua`) | exit ≠ 0 |
| `runner fails when a test file cannot load` | `broken/` (`x_test.lua` with a syntax error) | exit ≠ 0; output contains `x_test.lua` |
| `unformatted lua fails the check` | a temp copy of the repo's `tests/nvim/fixtures/runner/pass` with a mis-indented line, passed to `stylua --check` the way `test.sh` does | exit ≠ 0 |
| `a format failure does not hide test results` | run `test.sh` with `STYLUA="false"` (the script takes the stylua command from `$STYLUA`, default `stylua`) | exit ≠ 0; output still contains `passed,` |

Add to `tests/repo_test.sh`: `check "format.sh covers the tests" grep -q -E 'find .*tests' format.sh`.

And `tests/nvim/harness_test.lua`:

```lua
test("tests run in an isolated data directory", function()
  for _, what in ipairs({ "data", "state", "cache" }) do
    local p = vim.fn.stdpath(what)
    ok(p:find("dotfiles-nvim-test", 1, true), what .. " is not isolated: " .. p)
    ok(not vim.startswith(p, vim.env.HOME .. "/.local"), what .. " points into ~/.local")
  end
end)
test("tests load the config from the repository", function()
  eq(repo .. "/home/.config/nvim", vim.fn.stdpath("config"))
  local src = debug.getinfo(require("my.init").setup, "S").source
  ok(src:find(repo .. "/home/.config/nvim/lua/my/", 1, true), src)
end)
```

- [ ] **Step 2: Run to verify they fail**

Run: `bash tests/runner_test.sh; bash tests/repo_test.sh`
Expected: every runner case `not ok` (no runner yet); the `format.sh` check `not ok`.

- [ ] **Step 3: Implement `tests/nvim/pre.lua`, `tests/nvim/run.lua`, `test.sh`; extend `format.sh`**

`pre.lua` wraps `vim.deprecate` to append its first argument to `_G.deprecations`, then calls the original. `run.lua` takes the test directory from `_G.arg[1]`, defines the contract's globals, captures `startup` first, loads every `*_test.lua` in sorted order under `pcall`, runs tests under `xpcall` with the between-test cleanup, prints the summary and exits with `os.exit`. `test.sh` resolves `NVIM` and `T` as in the contract, handles `--clean` (`rm -rf "$T"`), runs the four stages, and exits with the OR of their statuses. `format.sh` adds `tests` to the stylua `find`.

- [ ] **Step 4: Run to verify**

Run: `bash tests/runner_test.sh && bash tests/repo_test.sh`
Expected: all `ok`. `./test.sh` itself still exits non-zero here, because the current config (lazy.nvim) is not yet migrated; that is expected until Task 3. Confirm `harness_test.lua`'s two tests appear in its output.

- [ ] **Step 5: Commit**

`test(nvim): add a dependency-free test runner and test.sh`

---

### Task 3: Plugin management with `vim.pack`, and LSP on the built-in API

**Files:**
- Create: `home/.config/nvim/lua/my/plugins.lua`, `home/.config/nvim/nvim-pack-lock.json` (generated)
- Delete: `home/.config/nvim/lua/my/lazy.lua`
- Modify: `home/.config/nvim/init.lua`, `lua/my/init.lua`, `lua/my/lsp.lua`, `lua/my/keymap.lua` (only what is needed so startup is clean: drop references to removed plugins), `env.sh`
- Create: `tests/nvim/plugins_test.lua`, `tests/nvim/lsp_test.lua`, `tests/nvim/fixtures/spies.lua`, `tests/nvim/fixtures/fake_ui.lua`, `tests/nvim/fixtures/dump.lua`
- Modify: `tests/repo_test.sh`, `tests/runner_test.sh`

**Interfaces:**
- Consumes: the harness contract.
- Produces:
  - `require("my.plugins").specs: vim.pack.Spec[]` — every entry a table with `src` (full `https://github.com/...` URL) and optional `version`; `require("my.plugins").setup()` calls `vim.pack.add(specs, { confirm = false })`.
  - `require("my.lsp").servers: string[]` = `{ "rust_analyzer", "gopls", "vimls", "lua_ls", "jdtls", "terraformls", "clangd", "intelephense", "denols" }`; `require("my.lsp").setup()`.
  - `tests/nvim/fixtures/spies.lua` (for `--cmd`): sets `package.preload["mason-lspconfig"]` and `package.preload["nvim-treesitter"]` to spies that record into `_G.captured = { mason_lspconfig = <setup opts>, parsers = <install arg> }`. `fake_ui.lua`: replaces `vim.api.nvim_list_uis` with a function returning one fake UI. `dump.lua` (for `-l`): prints `vim.json.encode(_G.captured or {})`. Task 6 reuses all three.

Plugin set after this task (22): `neovim/nvim-lspconfig`, `mason-org/mason.nvim`, `mason-org/mason-lspconfig.nvim`, `nvim-mini/mini.pairs`, `lewis6991/gitsigns.nvim`, `nvim-mini/mini.starter`, `nvim-treesitter/nvim-treesitter` (`version = "main"`), `folke/tokyonight.nvim`, `obaland/vfiler.vim`, `tpope/vim-fugitive`, `sindrets/diffview.nvim`, `thinca/vim-quickrun`, `haya14busa/vim-edgemotion`, `github/copilot.vim`, `nvim-telescope/telescope.nvim`, `nvim-lua/plenary.nvim`, `atusy/treemonkey.nvim`, `andersevenrud/nvim_context_vt`, `WilliamHsieh/overlook.nvim`, `rachartier/tiny-inline-diagnostic.nvim`, `rachartier/tiny-code-action.nvim`, `scrooloose/vim-slumlord`.

Removed (13): `lazy.nvim`, `nvim-cmp`, `cmp-nvim-lsp`, `vim-vsnip`, `nerdcommenter`, `vim-highlightedyank`, `vim-bracketed-paste`, `vim-smartword`, `vim-terraform`, `spelunker.vim`, `vim-smartinput`, `vim-gitgutter`, `vim-startify`.

- [ ] **Step 1: Write the failing tests**

`tests/nvim/plugins_test.lua`:

```lua
local installed = {} -- name -> vim.pack.get() entry
for _, p in ipairs(vim.pack.get()) do installed[p.spec.name] = p end

test("startup has no errors", function()
  eq("", startup.errmsg)
  ok(not startup.messages:find("E%d+:"), startup.messages)
  ok(not startup.messages:find("stack traceback"), startup.messages)
end)
test("startup has no deprecation warnings", function()
  eq({}, deprecations)
  ok(not startup.messages:lower():find("deprecated"), startup.messages)
end)
test("runs on a nightly build", function()
  ok(vim.version().prerelease, vim.inspect(vim.version()))
end)
test("colorscheme is tokyonight-night", function()
  eq("tokyonight-night", vim.g.colors_name)
  eq(nil, vim.api.nvim_get_hl(0, { name = "Normal" }).bg)
end)
test("config leaks no global M", function() eq(nil, rawget(_G, "M")) end)
```

plus two table-driven groups, one test per row so a failure names the row:

- `plugin <name> is installed` for each of the 22 names: `installed[name]` exists and `.active` is true. For `mason.nvim` and `mason-lspconfig.nvim` also `spec.src` contains `mason-org/`; for `nvim-treesitter` also `spec.version == "main"`.
- `plugin <name> is absent` for each of the 13 names: `installed[name] == nil` and no `runtimepath` entry ends in `/<name>`.

- `lockfile matches declared plugins`: decode `stdpath("config") .. "/nvim-pack-lock.json"`; the set of its plugin names equals the set of `require("my.plugins").specs` names (both directions), and for every installed plugin the lock's `rev` equals the entry's `rev`.
- `lockfile symlink survives a lock write`: in a temp directory, create `cfg/nvim/` containing symlinks to the repo's `init.lua`, `lua` and `nvim-pack-lock.json` (the layout `env.sh setup` creates); run a child Neovim with `XDG_CONFIG_HOME` = that temp `cfg` and the same data directory, executing `vim.pack.update(nil, { force = true, offline = true })` or, if that API differs on the nightly, the documented call that rewrites the lockfile without network; assert `vim.uv.fs_lstat(<temp>/cfg/nvim/nvim-pack-lock.json).type == "link"` afterwards, and that `git -C repo status --porcelain home/.config/nvim/nvim-pack-lock.json` is unchanged from before the child ran.

`tests/nvim/lsp_test.lua`:

```lua
local servers = { "rust_analyzer", "gopls", "vimls", "lua_ls", "jdtls", "terraformls", "clangd", "intelephense", "denols" }
for _, name in ipairs(servers) do
  test("lsp server " .. name .. " is enabled", function() ok(vim.lsp.is_enabled(name)) end)
end
test("servers outside the list stay disabled", function() ok(not vim.lsp.is_enabled("ts_ls")) end)
test("clangd keeps its command flags", function()
  eq({ "clangd", "--background-index", "--clang-tidy", "--completion-style=detailed" }, vim.lsp.config.clangd.cmd)
end)
test("intelephense targets php 8.2", function()
  eq("8.2", vim.lsp.config.intelephense.settings.intelephense.environment.phpVersion)
end)
test("denols keeps init options and root markers", function()
  local c = vim.lsp.config.denols
  eq(true, c.init_options.lint)
  eq(true, c.init_options.unstable)
  eq({ ["https://deno.land"] = true, ["https://cdn.nest.land"] = true, ["https://crux.land"] = true }, c.init_options.suggest.imports.hosts)
  eq({ "deno.json", "deno.jsonc" }, c.root_markers)
end)
test("with a ui mason installs exactly the enabled servers", function()
  local c = child({ "tests/nvim/fixtures/spies.lua", "tests/nvim/fixtures/fake_ui.lua" }, "tests/nvim/fixtures/dump.lua")
  local got = vim.deepcopy(c.mason_lspconfig.ensure_installed); table.sort(got)
  local want = vim.deepcopy(servers); table.sort(want)
  eq(want, got)
  eq(false, c.mason_lspconfig.automatic_enable)
  eq(nil, c.mason_lspconfig.handlers)
end)
test("headless start triggers no installs", function()
  local c = child({ "tests/nvim/fixtures/spies.lua" }, "tests/nvim/fixtures/dump.lua")
  eq({}, c.mason_lspconfig.ensure_installed or {})
  eq(nil, c.parsers)
end)
test("no lsp client starts without a server binary", function()
  local path = vim.env.PATH
  vim.env.PATH = ""
  vim.cmd.edit(vim.fn.tempname() .. ".php")
  vim.wait(200)
  vim.env.PATH = path
  eq({}, vim.lsp.get_clients())
  ok(not vim.fn.execute("messages"):find("E%d+:"))
end)
```

`tests/repo_test.sh`, append:

```bash
check "env.sh links the plugin lockfile" grep -q -F '${CONFIG_DIR}/nvim/nvim-pack-lock.json' env.sh
check "config does not use vim.loop" bash -c '! grep -rn "vim\.loop" home/.config/nvim'
```

`tests/runner_test.sh`, append:

| Test name | How | Assert |
|---|---|---|
| `cold start installs plugins without prompting` | `./test.sh --clean </dev/null` under `timeout 600` | exit 0 (a prompt would hang or fail on closed stdin) |
| `cold start fails fast when plugins cannot be fetched` | run the Neovim test command with a fresh empty `XDG_DATA_HOME` and `GIT_ALLOW_PROTOCOL=none` (git refuses every clone) under `timeout 120` | exit ≠ 0 and not 124 (no timeout); output is non-empty |

For the second case to hold, `run.lua` must exit non-zero immediately, printing `startup.messages`, when `startup.errmsg ~= ""` — add that to `run.lua` in this task.

- [ ] **Step 2: Run to verify they fail**

Run: `./test.sh`
Expected: `plugin … is installed` rows fail (`vim.pack.get()` is empty; lazy.nvim manages plugins), `lockfile …` fail (no lockfile), `servers outside…`/`with a ui…` fail, `config does not use vim.loop` and `env.sh links…` are `not ok`.

- [ ] **Step 3: Implement**

- `my/plugins.lua` as in Interfaces. `my/init.lua` calls `require("my.plugins").setup()` first; remove `my/lazy.lua`.
- `my/lsp.lua`: `vim.lsp.config(name, settings)` for clangd, intelephense, denols (denols uses `root_markers = { "deno.json", "deno.jsonc" }` instead of the lspconfig `root_pattern` helper); `vim.lsp.enable(M.servers)`; `require("mason").setup()`; `require("mason-lspconfig").setup({ ensure_installed = <M.servers when a UI is attached, else {}>, automatic_enable = false })`. Drop the nvim-cmp block and the `capabilities` wiring (Task 4 owns completion). Keep `updatetime = 500` and the three `LspReference*` highlights, expressed with `vim.o` and `vim.api.nvim_set_hl`; delete the dead commented autocmds.
- Remove every reference to the 13 removed plugins from the config so startup is clean. Keys that pointed at them are handled in Task 5; in this task only remove what would error.
- `env.sh`: add `"${CONFIG_DIR}/nvim/nvim-pack-lock.json"` to `FILES`.
- Replace `vim.loop` (it only lived in `lazy.lua`).

- [ ] **Step 4: Run to verify they pass**

Run: `./test.sh --clean`
Expected: all tests of this task `ok`; the first run clones 22 plugins and writes `home/.config/nvim/nvim-pack-lock.json`.

- [ ] **Step 5: Run again without `--clean`**

Run: `./test.sh`
Expected: same result, no network activity needed, `git status` shows no change to the lockfile.

- [ ] **Step 6: Format**

Run: `./format.sh && git diff --stat`
Expected: only intended files changed.

- [ ] **Step 7: Verify the UI condition in a real terminal session**

Run: `script -qec "$NVIM --clean --cmd 'lua io.open(\"/tmp/uis\",\"w\"):write(#vim.api.nvim_list_uis())' +q" /dev/null; cat /tmp/uis` (use the scratch directory the session provides instead of `/tmp`).
Expected: `1`. If it prints `0`, the UI is not attached during init on this nightly: move the two guarded installs into a `UIEnter` autocmd (once) instead of the inline condition, and change `fake_ui.lua` to fire `UIEnter` accordingly; the tests' meaning stays the same.

- [ ] **Step 8: Commit**

Two commits: `feat(nvim): manage plugins with vim.pack` (plugins.lua, lockfile, env.sh, init wiring, plugin tests) and `feat(nvim): configure lsp with vim.lsp.config and mason v2` (lsp.lua, lsp tests).

---

### Task 4: Completion, `<CR>`, and diagnostics

**Files:**
- Create: `home/.config/nvim/lua/my/completion.lua`, `tests/nvim/completion_test.lua`, `tests/nvim/diagnostic_test.lua`
- Modify: `lua/my/init.lua`, `lua/my/lsp.lua`, `lua/my/keymap.lua`

**Interfaces:**
- Consumes: Task 3's plugin set (mini.pairs, tiny-inline-diagnostic, tiny-code-action installed).
- Produces: `require("my.completion").setup()`; `require("my.completion").enter(): string` — the insert-mode `<CR>` expr function.

- [ ] **Step 1: Write the failing tests**

`tests/nvim/completion_test.lua`:

```lua
local function menu(items) -- opens the popup menu with these words, insert mode
  vim.keymap.set("i", "<F5>", function() vim.fn.complete(1, items) end, { buffer = true })
end
local function lines() return vim.api.nvim_buf_get_lines(0, 0, -1, false) end

test("completion option autocomplete is set", function() eq(true, vim.o.autocomplete) end)
test("completion option completeopt is set", function()
  for _, v in ipairs({ "menuone", "noselect", "popup" }) do ok(vim.o.completeopt:find(v, 1, true), v) end
end)
test("completion option ctrl-l is set", function() ok(vim.fn.maparg("<C-l>", "i") ~= "") end)
test("enter accepts the first item when the menu is open", function()
  menu({ "alpha", "beta" }); feed("i<F5><CR><Esc>"); eq({ "alpha" }, lines())
end)
test("enter accepts the selected item", function()
  menu({ "alpha", "beta" }); feed("i<F5><C-n><C-n><CR><Esc>"); eq({ "beta" }, lines())
end)
test("enter inserts a newline when the menu is closed", function()
  feed("ix<CR>y<Esc>"); eq({ "x", "y" }, lines())
  vim.cmd("%d"); feed("i(<CR>x<Esc>"); eq({ "(", "x", ")" }, vim.tbl_map(vim.trim, lines()))
end)
test("typing an open paren inserts the pair", function() feed("i(<Esc>"); eq({ "()" }, lines()) end)
test("lsp attach enables completion for capable clients", function() … end)
test("lsp attach skips clients without completion", function() … end)
```

For the two LspAttach tests: start an in-process fake server with `vim.lsp.start({ name = "fake", cmd = function(dispatchers) … end })` whose `initialize` reply advertises `completionProvider = { triggerCharacters = { "." } }` (capable) or no `completionProvider` (not capable). Capable: after attach, `vim.bo.omnifunc == "v:lua.vim.lsp.omnifunc"` and `vim.lsp.completion.get` is callable without error; additionally assert the observable the nightly docs give for an enabled buffer (check `:help vim.lsp.completion.enable()` — e.g. a buffer-local autocmd in the completion group). Not capable: attach raises no error (`vim.v.errmsg == ""`) and that same observable is absent.

`tests/nvim/diagnostic_test.lua`:

```lua
local ns = vim.api.nvim_create_namespace("test-diag")
local function two_diagnostics()
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "a", "b", "c", "d" })
  vim.diagnostic.set(ns, 0, { { lnum = 1, col = 0, message = "one" }, { lnum = 3, col = 0, message = "two" } })
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
end
test("diagnostics virtual text is off", function() eq(false, vim.diagnostic.config().virtual_text) end)
test("g] and g[ jump between diagnostics", function()
  two_diagnostics(); local before = #deprecations
  feed("g]"); eq(2, vim.api.nvim_win_get_cursor(0)[1])
  feed("g]"); eq(4, vim.api.nvim_win_get_cursor(0)[1])
  feed("g["); eq(2, vim.api.nvim_win_get_cursor(0)[1])
  eq(before, #deprecations)
end)
test("diagnostic jump with no diagnostics is silent", function()
  -- "silent" means no error; the built-in "No more valid diagnostics to move to" warning is allowed
  vim.v.errmsg = ""; feed("g]"); feed("g["); eq("", vim.v.errmsg); eq({ 1, 0 }, vim.api.nvim_win_get_cursor(0))
end)
test("inline diagnostics are drawn by tiny-inline-diagnostic", function()
  two_diagnostics(); vim.api.nvim_win_set_cursor(0, { 2, 0 }); vim.api.nvim_exec_autocmds("CursorMoved", {})
  local drawn = vim.wait(1000, function()
    for name, id in pairs(vim.api.nvim_get_namespaces()) do
      if name:lower():find("tiny") and #vim.api.nvim_buf_get_extmarks(0, id, 0, -1, {}) > 0 then return true end
    end
  end)
  ok(drawn, "no tiny-inline-diagnostic extmark")
  ok(vim.fn.maparg("gx", "n") ~= "")
end)
```

- [ ] **Step 2: Run to verify they fail**

Run: `./test.sh`
Expected: the option, `<CR>`, pair, attach, `virtual text`, and deprecation-count assertions fail (built-in `<CR>` yields `{ "alpha", "" }`-style results or leaves the first item unaccepted; `goto_next` raises the deprecation count).

- [ ] **Step 3: Implement**

- `my/completion.lua`: `vim.o.autocomplete = true`; `completeopt` containing `menuone,noselect,popup`; `<C-l>` in insert mode triggers completion (`vim.lsp.completion.get()` when a completion client is attached, else `<C-x><C-n>`); `require("mini.pairs").setup()`; then map insert `<CR>` (expr) to `M.enter`, set after mini.pairs so it wins:
  - menu closed → return mini.pairs' own `<CR>` keys (see `:help MiniPairs.cr()`);
  - menu open, nothing selected (`vim.fn.complete_info({ "selected" }).selected == -1`) → `<C-n><C-y>`;
  - menu open, item selected → `<C-y>`.
- `my/lsp.lua`: an `LspAttach` autocmd in an augroup named `my.lsp` that calls `vim.lsp.completion.enable(true, client.id, buf, { autotrigger = true })` only when `client:supports_method("textDocument/completion")`; `vim.diagnostic.config({ virtual_text = false })`.
- `my/keymap.lua`: `g]` / `g[` use `vim.diagnostic.jump({ count = 1 | -1, float = … })` per the nightly's `:help vim.diagnostic.jump()`.
- Snippets need no code: built-in LSP completion expands snippet items through `vim.snippet`.

- [ ] **Step 4: Run to verify they pass**

Run: `./test.sh`
Expected: all `ok`. Run it a second time; same result.

- [ ] **Step 5: Commit**

`feat(nvim): use built-in completion and keep Enter-to-accept` and `fix(nvim): jump diagnostics with vim.diagnostic.jump`.

---

### Task 5: Keymaps and library modules

**Files:**
- Create: `home/.config/nvim/lua/my/git.lua`, `tests/nvim/keymap_test.lua`, `tests/nvim/lib_test.lua`
- Modify: `lua/my/keymap.lua`, `lua/my/init.lua`, `lua/my/lib/mapset.lua`, `lua/my/lib/favorite_buffer.lua`, `lua/my/lib/quickrun.lua`, `lua/my/lib/tiny_code.lua`, `lua/my/lib/vfiler.lua`

**Interfaces:**
- Consumes: Task 3's plugins (gitsigns, mini.starter, vfiler, quickrun installed).
- Produces: `require("my.git").setup()`. Library signatures are unchanged: `mapset.<mode>(lhs)({ desc?, [1] = body, … })`, `mapset_local`, `favorite_buffer.register()/jump()`, `quickrun.run()/cleanup()`, `vfiler.open()`.

- [ ] **Step 1: Write the failing tests**

`tests/nvim/keymap_test.lua`:

- `keymap <mode> <lhs> exists`, one test per row, 33 rows: modes `x` and `o` for `m`; mode `n` for `gx gh gf gr qd qD gi gj gn ga ge g] g[ <C-j> <C-k> tt sa <ESC> q <C-c> <C-e> s* s<Space> pd pc pu gt tn ts tv td`. Assert `vim.fn.maparg(lhs, mode) ~= ""` or the map has a callback (`vim.fn.maparg(lhs, mode, false, true).callback`).
- `insert mode has no <lhs> map`, 4 rows `tn ts tv td`: `vim.fn.maparg(lhs, "i") == ""`.
- `<lhs> splits <direction>`, 2 rows: after `feed("ts")` there are two windows whose `nvim_win_get_position` rows are equal and columns differ (side by side); after `feed("tv")` columns are equal and rows differ (stacked).
- `<lhs> is described as <desc>`, 2 rows: `maparg("ts","n",false,true).desc == "Vertical split"`, `tv` → `"Horizontal split"`.
- `git buffer gets hunk keymaps`: create a temp git repo (`git init`, commit one file with a throwaway identity passed via `-c user.name=t -c user.email=t@example.invalid`), edit the file's buffer and change a line; `vim.wait(3000, …)` until a buffer-local `]c` exists; then assert buffer-local normal maps `]c`, `[c`, `<leader>hp`, `<leader>hs`, `<leader>hu` and `o`/`x` maps `ic`, `ac`.
- `non-git buffer gets no hunk keymaps`: edit a temp file outside any repo, `vim.wait(500)`, assert no buffer-local `]c`, and `vim.v.errmsg == ""`.
- `gcc toggles a line comment`: lua buffer with line `local x = 1`; `feed("gcc")` → `-- local x = 1`; again → original.
- `sa opens the start screen`: `feed("sa")`; `vim.bo.filetype == "ministarter"`.
- `ctrl-c with no quickrun session is silent`: `vim.v.errmsg = ""`; `feed("<C-c>")`; `vim.v.errmsg == ""`; and `maparg("<C-c>","n",false,true).expr == 1`.
- `ctrl-c sweeps a running quickrun session`: replace `vim.fn["quickrun#is_running"]` with a function returning 1 and `vim.fn["quickrun#sweep_sessions"]` with one that sets a flag (restore both afterwards); call `require("my.lib.quickrun").cleanup()`; the flag is set and the return value is `""` (with `expr = true` the return value is typed as keys, so the sweep's own return value must not leak). With `is_running` returning 0 the return value is `"<C-c>"`.
- `explorer opens at the file's directory`, `explorer opens at cwd for an unnamed buffer`, `explorer opens at a directory buffer's path`: replace `package.loaded["vfiler"]` with `{ start = function(path, opts) captured = { path, opts } end }` (restore afterwards); call `require("my.lib.vfiler").open()` from (a) a buffer editing `<tmp>/a/file.txt` → path is `<tmp>/a`; (b) an unnamed buffer with cwd `<tmp>/b` → `<tmp>/b`; (c) a buffer whose name is directory `<tmp>/c` → `<tmp>/c`. In all three `opts.options.layout == "left"` and `opts.options.width == 40`.
- `opening a directory raises no error`: `vim.v.errmsg = ""`; `vim.cmd.edit(<tmp dir>)`; `vim.v.errmsg == ""` and `:messages` has no `E%d+:`.

`tests/nvim/lib_test.lua`:

- `mapset.<name> maps mode(s) <modes>`, 14 rows: `n→{n}`, `x→{x}`, `o→{o}`, `i→{i}`, `c→{c}`, `s→{s}`, `t→{t}`, `nx→{n,x}`, `xs→{x,s}`, `xo→{x,o}`, `nxo→{n,x,o}`, `ic→{i,c}`, `ia→{ia}`, `ca→{ca}`. For each: map a unique lhs with body `"<Nop>"`; for plain modes assert `maparg(lhs, mode) ~= ""` for every listed mode and `== ""` for every other mode among `n x s o i c t`; for `ia`/`ca` assert via `vim.fn.maparg(lhs, "i"|"c", true)` (abbreviation lookup). Delete the map afterwards.
- `mapset_local is buffer local`: map in buffer A; `maparg` non-empty in A, empty after switching to a new buffer B.
- `an explicit buffer option wins over the local default`: `mapset_local.n(lhs)({ "<Nop>", buffer = false })` → visible from another buffer.
- `mapset passes options through`: `mapset.n(lhs)({ "<Nop>", desc = "hello" })` → `maparg(lhs,"n",false,true).desc == "hello"`.
- `mapset rejects a call without a body`: `pcall(mapset.n(lhs), { desc = "x" })` returns false.
- `jump returns to the registered buffer`, `jump without a registered buffer is a no-op` (fresh module state via `package.loaded["my.lib.favorite_buffer"] = nil`), `jump after the buffer is wiped is a no-op` (register, `bwipeout`, jump: no error, current buffer unchanged), `registering again replaces the favorite`, `registering notifies with the buffer name` (replace `vim.notify` with a recorder, restore afterwards; the message contains the buffer's name).

- [ ] **Step 2: Run to verify they fail**

Run: `./test.sh`
Expected failures include: `insert mode has no tn map`, the two descriptions, hunk keymaps, `sa opens the start screen`, `mapset.s maps mode(s) s`, `jump after the buffer is wiped`, `ctrl-c … silent` (`expr` is not set), `config leaks no global M` (already failing since Task 3 — `tiny_code.lua`/`vfiler.lua`).

- [ ] **Step 3: Implement**

- `lib/mapset.lua`: remove the duplicated definition block; `s = mapset_with_mode("s")`.
- `lib/tiny_code.lua`, `lib/vfiler.lua`: `local M = {}`.
- `lib/quickrun.lua`: `cleanup()` returns `""` after sweeping when a session is running, `"<C-c>"` otherwise.
- `lib/favorite_buffer.lua`: `jump` does nothing unless `vim.api.nvim_buf_is_valid(favorite_buffer)`.
- `keymap.lua`: delete the four insert-mode maps; descriptions `ts` → `"Vertical split"`, `tv` → `"Horizontal split"` (commands unchanged: `ts` runs `:vsplit`, `tv` runs `:split`); `<C-c>` map gets `expr = true`; `sa` calls `require("mini.starter").open()`; require modules with dots.
- `my/git.lua`: `require("gitsigns").setup({ on_attach = … })` defining, buffer-local: `]c` / `[c` → next / previous hunk, `<leader>hp` preview hunk, `<leader>hs` stage hunk, `<leader>hu` reset hunk, and `ic`, `ac` in `o` and `x` → select hunk. Use the function names from the installed gitsigns' `:help gitsigns` (they have been renamed across versions).
- `init.lua` (`my/init.lua`): call `require("mini.starter").setup()` and `require("my.git").setup()`.

- [ ] **Step 4: Run to verify they pass**

Run: `./test.sh`, twice.
Expected: all `ok` both times.

- [ ] **Step 5: Commit**

Split by concern: `fix(nvim): repair mapset, favorite buffer and leaked globals`; `fix(nvim): drop insert-mode tab maps and correct split descriptions`; `feat(nvim): replace gitgutter and startify with gitsigns and mini.starter`.

---

### Task 6: Options, indentation, editing support, treesitter

**Files:**
- Create: `home/.config/nvim/lua/my/treesitter.lua`, `tests/nvim/options_test.lua`, `tests/nvim/editing_test.lua`
- Modify: `lua/my/init.lua`, `lua/my/common.lua`, `lua/my/search.lua`, `lua/my/display.lua`, `lua/my/color.lua`, `lua/my/tabstop.lua`, `tests/nvim/lsp_test.lua`

**Interfaces:**
- Consumes: Task 3's `spies.lua` / `fake_ui.lua` / `dump.lua` and `child`.
- Produces: `require("my.treesitter").parsers: string[]` = `{ "c", "cpp", "rust", "go", "vim", "lua", "java", "terraform", "php", "typescript", "javascript", "markdown", "bash", "fish" }`; `require("my.treesitter").setup()`.

- [ ] **Step 1: Write the failing tests**

`tests/nvim/options_test.lua`:

- `option <name> is <value>`, 19 rows: `autochdir=true`, `swapfile=false`, `clipboard="unnamedplus"`, `ignorecase=true`, `showmatch=true`, `matchtime=1`, `number=true`, `relativenumber=true`, `cursorline=true`, `list=true`, `cmdheight=2`, `updatetime=500`, `termguicolors=true`, and six rows for `vim.opt.listchars:get()`: `tab="»-"`, `trail="-"`, `eol="↲"`, `extends="»"`, `precedes="«"`, `nbsp="%"`.
- `highlight <group> keeps its colors`, 6 rows via `vim.api.nvim_get_hl(0, { name = g })`: `LspReferenceText`, `LspReferenceRead`, `LspReferenceWrite` → `underline == true`, `fg == 0xA00000`, `bg == 0x104040`; `NonText`, `Whitespace` → `fg == 0x565f89`; `LineAdove` → `fg == 0xffe5b4`.
- `filetype <ft> indents with <width> <kind>`, 17 rows. For each: new buffer, `vim.bo.filetype = ft`, assert `tabstop`, `shiftwidth`, `expandtab`, and `softtabstop == -1`. Width 2 spaces: `c cpp javascript javascriptreact typescript typescriptreact html lua vim bash fish sh ruby`. Width 4 spaces: `cs python rust`. Width 4 tabs (`expandtab == false`): `go`.
- `unknown and empty filetypes use the default indent`: for `ft = "zzz"` and for a fresh buffer with `filetype == ""`: `tabstop == 4`, `shiftwidth == 4`, `expandtab == true`.

`tests/nvim/editing_test.lua`:

```lua
test("yanking highlights the yanked range", function()
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "hello" }); feed("yy")
  local id = vim.api.nvim_get_namespaces()["nvim.hlyank"] -- confirm the name in :help vim.hl.on_yank()
  ok(id and #vim.api.nvim_buf_get_extmarks(0, id, 0, -1, {}) > 0)
end)
for _, row in ipairs({
  { kind = "a misspelled word", word = "teh", bad = true },
  { kind = "a camelCase identifier", word = "getUserName", bad = false },
  { kind = "japanese text", word = "日本語", bad = false },
}) do
  test("spell check flags " .. row.kind .. " as " .. (row.bad and "bad" or "good"), function()
    eq(row.bad, vim.fn.spellbadword(row.word)[1] ~= "")
  end)
end
test("tf files are detected as terraform", function()
  vim.cmd.edit(vim.fn.tempname() .. ".tf"); eq("terraform", vim.bo.filetype)
end)
test("treesitter starts for a filetype with a parser", function()
  vim.cmd.edit(vim.fn.tempname() .. ".lua"); ok(vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()])
end)
test("missing parser is silent", function()
  vim.v.errmsg = ""; vim.cmd.edit(vim.fn.tempname() .. ".php")
  eq("", vim.v.errmsg); eq(nil, vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()])
end)
```

`tests/nvim/lsp_test.lua`, add:

```lua
test("with a ui the parser set is requested", function()
  local c = child({ "tests/nvim/fixtures/spies.lua", "tests/nvim/fixtures/fake_ui.lua" }, "tests/nvim/fixtures/dump.lua")
  local want = { "bash", "c", "cpp", "fish", "go", "java", "javascript", "lua", "markdown", "php", "rust", "terraform", "typescript", "vim" }
  local got = vim.deepcopy(c.parsers); table.sort(got); eq(want, got)
end)
```

- [ ] **Step 2: Run to verify they fail**

Run: `./test.sh`
Expected failures include: `filetype javascript indents with 2 spaces`, `filetype python …` (softtabstop), `yanking highlights…`, the three spell rows, `treesitter starts…`, `with a ui the parser set is requested`. Rows that already pass (most options, highlights) are regression guards for the cleanup in Step 3; note which ones were already green in the task report.

- [ ] **Step 3: Implement**

- `tabstop.lua`: key the table by the 17 filetypes above; `softtabstop = -1` globally; default branch unchanged (4 / 4 / spaces).
- `common.lua`, `search.lua`, `display.lua`, `color.lua`: keep exactly the 19 tested options plus anything else that is not a Neovim default; remove assignments that restate defaults (`errorbells`, `history`, `wrapscan`, `incsearch`, `hlsearch`, `showcmd`, `laststatus`, `display+=lastline`, `winblend`, `pumblend` — confirm each against `:help '<opt>'` on the nightly before deleting). Add `vim.o.spell = true`, `spelllang = "en,cjk"`, `spelloptions = "camel"`, and a `TextYankPost` autocmd (augroup `my.yank`) calling `vim.hl.on_yank()`.
- `my/treesitter.lua`: a `FileType` autocmd that calls `pcall(vim.treesitter.start)`; when a UI is attached, `require("nvim-treesitter").install(M.parsers)` (confirm the call in the plugin's README for the `main` branch).
- `my/init.lua`: call `require("my.treesitter").setup()`.

- [ ] **Step 4: Run to verify they pass**

Run: `./test.sh`, twice.
Expected: all `ok` both times.

- [ ] **Step 5: Commit**

`fix(nvim): key indentation by filetype`; `feat(nvim): replace yank, spell and terraform plugins with built-ins`; `feat(nvim): start treesitter and install parsers when a ui is attached`; `refactor(nvim): drop options that restate defaults`.

---

### Task 7: Documentation and whole-system verification

**Files:**
- Modify: `README.md`, `tests/runner_test.sh`

**Interfaces:**
- Consumes: everything above.

- [ ] **Step 1: Write the failing test** in `tests/runner_test.sh`:

| Test name | How | Assert |
|---|---|---|
| `leftover lazy.nvim data is ignored` | copy nothing; create an extra data dir containing `nvim/lazy/lazy.nvim/lua/lazy/init.lua` with `error("old lazy loaded")` plus a symlink of the isolated `nvim/site` into it; start Neovim with `XDG_DATA_HOME` set to it and `-l` a script printing `vim.v.errmsg` and whether any `runtimepath` entry contains `/lazy/` | printed errmsg empty; no `/lazy/` entry |

- [ ] **Step 2: Run to verify** — it should already pass if nothing references the lazy directory; if it fails, fix the cause in the config. (This is a guard, not a red-first test; say so in the report.)

- [ ] **Step 3: Update `README.md`**: replace the lazy.nvim link with a line saying plugins are managed by built-in `vim.pack` with `home/.config/nvim/nvim-pack-lock.json`; add:

```
Run checks:            ./test.sh            (./test.sh --clean for a cold start)
Update Neovim nightly: nix flake update neovim-nightly-overlay && ./env.sh install
Update plugins:        :lua vim.pack.update()   then commit nvim-pack-lock.json
```

- [ ] **Step 4: Full verification**

Run: `./test.sh --clean` then `./test.sh`
Expected: exit 0 both times; the second run's Neovim stage finishes without network.
Run: `git status --porcelain`
Expected: empty after commit.

- [ ] **Step 5: Commit**

`docs: describe the nightly, vim.pack and test workflow`

- [ ] **Step 6: Report to the user** (not automated, the user's machine state): after merging, run `./env.sh install` (nightly into the profile) and `./env.sh setup` (links the lockfile); the old `~/.local/share/nvim/lazy/` and `~/.config/nvim/lazy-lock.json` can be deleted; macOS was not exercised.
