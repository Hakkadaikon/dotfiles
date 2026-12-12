-- LSP on the built-in API: declared servers enabled, settings preserved,
-- mason installs only with a UI attached, nothing starts without a binary.
local servers =
  { "rust_analyzer", "gopls", "vimls", "lua_ls", "jdtls", "terraformls", "clangd", "intelephense", "denols" }

for _, name in ipairs(servers) do
  test("lsp server " .. name .. " is enabled", function()
    ok(vim.lsp.is_enabled(name))
  end)
end

test("servers outside the list stay disabled", function()
  ok(not vim.lsp.is_enabled("ts_ls"))
end)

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
  eq(
    { ["https://deno.land"] = true, ["https://cdn.nest.land"] = true, ["https://crux.land"] = true },
    c.init_options.suggest.imports.hosts
  )
  eq({ "deno.json", "deno.jsonc" }, c.root_markers)
end)

test("with a ui mason installs exactly the enabled servers", function()
  local c =
    child({ "tests/nvim/fixtures/spies.lua", "tests/nvim/fixtures/fake_ui.lua" }, "tests/nvim/fixtures/dump.lua")
  local got = vim.deepcopy(c.mason_lspconfig.ensure_installed)
  table.sort(got)
  local want = vim.deepcopy(servers)
  table.sort(want)
  eq(want, got)
  eq(false, c.mason_lspconfig.automatic_enable)
  eq(nil, c.mason_lspconfig.handlers)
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

test("headless start triggers no installs", function()
  local c = child({ "tests/nvim/fixtures/spies.lua" }, "tests/nvim/fixtures/dump.lua")
  eq({}, c.mason_lspconfig.ensure_installed or {})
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
