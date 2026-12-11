-- Loaded with --cmd before the config. Records every vim.deprecate() call so
-- tests can assert "no deprecation warnings" (see the test harness contract).
_G.deprecations = {}

local orig_deprecate = vim.deprecate
vim.deprecate = function(name, ...)
  table.insert(_G.deprecations, name)
  return orig_deprecate(name, ...)
end
