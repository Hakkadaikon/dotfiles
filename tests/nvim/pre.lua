-- Loaded with --cmd before the config. Records every vim.deprecate() call so
-- tests can assert "no deprecation warnings" (see the test harness contract).
_G.deprecations = {}

local orig_deprecate = vim.deprecate
vim.deprecate = function(name, ...)
  table.insert(_G.deprecations, name)
  return orig_deprecate(name, ...)
end

-- Tests must not start copilot's external node server (it may reach the
-- network). The standard load guard stops plugin/copilot.vim entirely; the
-- plugin stays installed and active in vim.pack.
vim.g.loaded_copilot = 1

-- Harness contract global `lsp_spawns`: the command line of every external
-- language server process this session spawns. Core spawns servers only
-- through vim.lsp.rpc.start (runtime lsp/client.lua); in-process fake servers
-- use a function cmd and never reach it. run.lua reports after the last test
-- that this list stayed empty.
_G.lsp_spawns = {}

local rpc = vim.lsp.rpc
local orig_rpc_start = rpc.start
rpc.start = function(cmd, ...)
  table.insert(_G.lsp_spawns, table.concat(cmd, " "))
  return orig_rpc_start(cmd, ...)
end
