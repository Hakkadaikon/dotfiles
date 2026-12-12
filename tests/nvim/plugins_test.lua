-- Plugin management via vim.pack: the declared set is installed and active,
-- the removed set is gone, and the lockfile stays in sync with the specs.
local installed = {} -- name -> vim.pack.get() entry
for _, p in ipairs(vim.pack.get()) do
  installed[p.spec.name] = p
end

-- Snapshot at load time, before any test runs: tests in other files trigger
-- LSP activation, whose plugin code may legitimately hit deprecated shims.
local startup_deprecations = vim.deepcopy(deprecations)
-- This file loads last, so if the runner's between-test cleanup ran before
-- loading instead of right before the first test, this buffer would already
-- be the cleaned, modifiable one instead of the real startup buffer.
local startup_modifiable = vim.bo.modifiable

test("startup has no errors", function()
  eq("", startup.errmsg)
  ok(not startup.messages:find("E%d+:"), startup.messages)
  ok(not startup.messages:find("stack traceback"), startup.messages)
end)

test("startup has no deprecation warnings", function()
  eq({}, startup_deprecations)
  ok(not startup.messages:lower():find("deprecated"), startup.messages)
end)

test("startup snapshot runs before the runner's cleanup", function()
  eq(false, startup_modifiable)
end)

-- With copilot disabled and no server attaching, this no longer exercises the
-- vim.uri_from_bufnr shim; the direct assertion lives in
-- `the vim.uri_from_bufnr alias plugins call records no deprecation`.
test("opening a file raises no deprecation warning", function()
  local before = #deprecations
  local with_git_only_path = dofile("tests/nvim/fixtures/git_only_path.lua")
  with_git_only_path(function() -- no server binary, so the lua filetype starts nothing
    vim.cmd.edit(vim.fn.tempname() .. ".lua")
    vim.wait(500) -- nvim-lspconfig attaches asynchronously
  end)
  eq(before, #deprecations)
  local messages = vim.fn.execute("messages")
  ok(not messages:lower():find("deprecated"), messages)
  ok(not messages:find("E%d+:"), messages)
  ok(not messages:find("stack traceback"), messages)
end)

test("the vim.uri_from_bufnr alias plugins call records no deprecation", function()
  local before = #deprecations
  eq(vim.uri.from_buf(0), vim.uri_from_bufnr(0))
  eq(before, #deprecations)
end)

test("runs on a nightly build", function()
  ok(vim.version().prerelease, vim.inspect(vim.version()))
end)

test("colorscheme is tokyonight-night", function()
  eq("tokyonight-night", vim.g.colors_name)
  eq(nil, vim.api.nvim_get_hl(0, { name = "Normal" }).bg)
end)

test("config leaks no global M", function()
  eq(nil, rawget(_G, "M"))
end)

local wanted = {
  "nvim-lspconfig",
  "mason.nvim",
  "mason-lspconfig.nvim",
  "mini.pairs",
  "gitsigns.nvim",
  "mini.starter",
  "nvim-treesitter",
  "tokyonight.nvim",
  "vfiler.vim",
  "vim-fugitive",
  "diffview.nvim",
  "vim-quickrun",
  "vim-edgemotion",
  "copilot.vim",
  "telescope.nvim",
  "plenary.nvim",
  "treemonkey.nvim",
  "nvim_context_vt",
  "overlook.nvim",
  "tiny-inline-diagnostic.nvim",
  "tiny-code-action.nvim",
  "vim-slumlord",
}
for _, name in ipairs(wanted) do
  test("plugin " .. name .. " is installed", function()
    local p = installed[name]
    ok(p, name .. " is not managed by vim.pack")
    ok(p.active, name .. " is not active")
    if name == "mason.nvim" or name == "mason-lspconfig.nvim" then
      ok(p.spec.src:find("mason-org/", 1, true), p.spec.src)
    end
    if name == "nvim-treesitter" then
      eq("main", p.spec.version)
    end
  end)
end

local removed = {
  "lazy.nvim",
  "nvim-cmp",
  "cmp-nvim-lsp",
  "vim-vsnip",
  "nerdcommenter",
  "vim-highlightedyank",
  "vim-bracketed-paste",
  "vim-smartword",
  "vim-terraform",
  "spelunker.vim",
  "vim-smartinput",
  "vim-gitgutter",
  "vim-startify",
}
for _, name in ipairs(removed) do
  test("plugin " .. name .. " is absent", function()
    eq(nil, installed[name])
    for _, rtp in ipairs(vim.opt.runtimepath:get()) do
      ok(not vim.endswith(rtp, "/" .. name), rtp)
    end
  end)
end

test("lockfile matches declared plugins", function()
  local path = vim.fn.stdpath("config") .. "/nvim-pack-lock.json"
  local lock = vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
  local lock_names, spec_names = {}, {}
  for name in pairs(lock.plugins) do
    lock_names[name] = true
  end
  for _, spec in ipairs(require("my.plugins").specs) do
    spec_names[spec.name or spec.src:match("([^/]+)$")] = true
  end
  eq(spec_names, lock_names)
  for _, p in ipairs(vim.pack.get()) do
    eq(lock.plugins[p.spec.name].rev, p.rev, p.spec.name)
  end
end)

test("lockfile symlink survives a lock write", function()
  local lock_path = repo .. "/home/.config/nvim/nvim-pack-lock.json"
  local repo_lock = table.concat(vim.fn.readfile(lock_path), "\n") .. "\n"
  local tmp = vim.fn.tempname()
  local cfg = tmp .. "/cfg/nvim"
  vim.fn.mkdir(cfg, "p")
  local src = repo .. "/home/.config/nvim"
  -- The symlink points at a temp copy, never the repo's lockfile: a forced
  -- lock write must go through the link, not replace it. The copy gets an
  -- extra trailing newline so the rewrite is observable (vim.pack normalizes
  -- it away).
  local lock_copy = tmp .. "/nvim-pack-lock.json"
  local lines = vim.fn.readfile(lock_path)
  table.insert(lines, "")
  vim.fn.writefile(lines, lock_copy)
  assert(vim.uv.fs_symlink(src .. "/init.lua", cfg .. "/init.lua"))
  assert(vim.uv.fs_symlink(src .. "/lua", cfg .. "/lua", { dir = true }))
  assert(vim.uv.fs_symlink(lock_copy, cfg .. "/nvim-pack-lock.json"))
  local result = vim
    .system({
      vim.v.progpath,
      "--cmd",
      "luafile " .. repo .. "/tests/nvim/pre.lua", -- guards against server spawns
      "--headless",
      "-u",
      cfg .. "/init.lua",
      -- target = "lockfile" keeps every plugin at its pinned revision (the
      -- default target would move pins to the clone's default-branch HEAD);
      -- force still rewrites the lockfile, which is the write under test.
      '+lua vim.pack.update(nil, { force = true, offline = true, target = "lockfile" })',
      "+qa!",
    }, { text = true, timeout = 120000, env = { XDG_CONFIG_HOME = tmp .. "/cfg" } })
    :wait()
  eq(0, result.code, (result.stderr or "") .. (result.stdout or ""))
  eq("link", vim.uv.fs_lstat(cfg .. "/nvim-pack-lock.json").type)
  -- Rewritten through the link (extra newline gone) with identical revisions.
  eq(repo_lock, table.concat(vim.fn.readfile(lock_copy), "\n") .. "\n")
  -- The repo's lockfile stayed byte-identical.
  eq(repo_lock, table.concat(vim.fn.readfile(lock_path), "\n") .. "\n")
  vim.fn.delete(tmp, "rf")
end)
