-- LSP on the built-in API: declared servers enabled, settings preserved,
-- parsers install only with a UI attached, mise shims go on PATH, nothing
-- starts without a binary.
local servers = {
  "rust_analyzer",
  "gopls",
  "vimls",
  "lua_ls",
  "terraformls",
  "clangd",
  "intelephense",
  "bashls",
  "tsc",
  "ty",
  "ruff",
  "nixd",
  "fish_lsp",
  "marksman",
  "jsonls",
  "yamlls",
  "tombi",
}

for _, name in ipairs(servers) do
  test("lsp server " .. name .. " is enabled", function()
    ok(vim.lsp.is_enabled(name))
  end)
end

for _, name in ipairs({ "ts_ls", "denols", "jdtls" }) do
  test("lsp server " .. name .. " stays disabled", function()
    ok(not vim.lsp.is_enabled(name))
  end)
end

test("clangd keeps its command flags", function()
  eq({ "clangd", "--background-index", "--clang-tidy", "--completion-style=detailed" }, vim.lsp.config.clangd.cmd)
end)

test("intelephense targets php 8.2", function()
  eq("8.2", vim.lsp.config.intelephense.settings.intelephense.environment.phpVersion)
end)

test("lua_ls knows the neovim runtime", function()
  local lua = vim.lsp.config.lua_ls.settings.Lua
  eq("LuaJIT", lua.runtime.version)
  eq({ vim.env.VIMRUNTIME }, lua.workspace.library)
  eq(false, lua.workspace.checkThirdParty)
end)

-- Asks lua_ls's root_dir for a file without opening it (opening would start
-- the server); returns the root it reports, or nil when it reports none.
local function lua_ls_root(path)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(buf, path)
  local root
  vim.lsp.config.lua_ls.root_dir(buf, function(dir)
    root = dir
  end)
  vim.api.nvim_buf_delete(buf, { force = true })
  return root
end

test("lua_ls roots a symlinked file at the linked repo", function()
  local base = vim.fn.tempname()
  vim.fn.mkdir(base .. "/repo/.git", "p")
  vim.fn.mkdir(base .. "/repo/conf", "p")
  vim.fn.writefile({}, base .. "/repo/conf/init.lua")
  vim.uv.fs_symlink(base .. "/repo/conf", base .. "/link")
  eq(vim.uv.fs_realpath(base .. "/repo"), lua_ls_root(base .. "/link/init.lua"))
end)

test("lua_ls falls back to the file's directory", function()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  vim.fn.writefile({}, dir .. "/a.lua")
  eq(vim.uv.fs_realpath(dir), lua_ls_root(dir .. "/a.lua"))
end)

test("lua_ls never roots at the home directory", function()
  local home = vim.fn.tempname()
  vim.fn.mkdir(home, "p")
  vim.fn.writefile({}, home .. "/a.lua")
  local saved = vim.env.HOME
  vim.env.HOME = vim.uv.fs_realpath(home)
  local ok_, root = pcall(lua_ls_root, home .. "/a.lua")
  vim.env.HOME = saved
  ok(ok_, root)
  eq(nil, root)
end)

-- Runs fn with env overrides (false unsets), restoring them and PATH after.
local function with_env(env, fn)
  local saved = { PATH = vim.env.PATH }
  for k, v in pairs(env) do
    saved[k] = vim.env[k] or false
    vim.env[k] = v or nil
  end
  local ok_, err = pcall(fn)
  for k, v in pairs(saved) do
    vim.env[k] = v or nil
  end
  assert(ok_, err)
end

test("mise shims from MISE_DATA_DIR go on PATH exactly once", function()
  local data = vim.fn.tempname()
  vim.fn.mkdir(data .. "/shims", "p")
  with_env({ MISE_DATA_DIR = data }, function()
    local before = vim.env.PATH
    require("my.lsp").add_mise_shims()
    require("my.lsp").add_mise_shims()
    eq(data .. "/shims:" .. before, vim.env.PATH)
  end)
  vim.fn.delete(data, "rf")
end)

test("mise shims default to XDG_DATA_HOME/mise/shims", function()
  local xdg = vim.fn.tempname()
  vim.fn.mkdir(xdg .. "/mise/shims", "p")
  with_env({ MISE_DATA_DIR = false, XDG_DATA_HOME = xdg }, function()
    local before = vim.env.PATH
    require("my.lsp").add_mise_shims()
    eq(xdg .. "/mise/shims:" .. before, vim.env.PATH)
  end)
  vim.fn.delete(xdg, "rf")
end)

test("missing mise shims leave PATH unchanged", function()
  with_env({ MISE_DATA_DIR = vim.fn.tempname() }, function()
    local before = vim.env.PATH
    require("my.lsp").add_mise_shims()
    eq(before, vim.env.PATH)
  end)
end)

test("with a ui the parser set is requested", function()
  local c =
    child({ "tests/nvim/fixtures/spies.lua", "tests/nvim/fixtures/fake_ui.lua" }, "tests/nvim/fixtures/dump.lua")
  local want = {
    "bash",
    "c",
    "cpp",
    "fish",
    "go",
    "java",
    "javascript",
    "lua",
    "markdown",
    "php",
    "rust",
    "terraform",
    "typescript",
    "vim",
  }
  local got = vim.deepcopy(c.parsers)
  table.sort(got)
  eq(want, got)
end)

test("headless start requests no parsers", function()
  local c = child({ "tests/nvim/fixtures/spies.lua" }, "tests/nvim/fixtures/dump.lua")
  eq(nil, c.parsers)
end)

test("no lsp client starts without a server binary", function()
  local with_git_only_path = dofile("tests/nvim/fixtures/git_only_path.lua")
  with_git_only_path(function()
    vim.cmd.edit(vim.fn.tempname() .. ".php")
    vim.wait(200)
  end)
  eq({}, vim.lsp.get_clients())
  local messages = vim.fn.execute("messages")
  ok(not messages:find("E%d+:"), messages)
  ok(not messages:find("stack traceback"), messages)
end)
