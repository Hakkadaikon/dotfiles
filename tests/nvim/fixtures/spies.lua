-- Loaded with --cmd before the config. Replaces the modules that would
-- install things with spies recording into _G.captured (see dump.lua).
_G.captured = {}

package.preload["mason-lspconfig"] = function()
  return {
    setup = function(opts)
      _G.captured.mason_lspconfig = opts
    end,
  }
end

package.preload["nvim-treesitter"] = function()
  return {
    install = function(parsers)
      _G.captured.parsers = parsers
    end,
  }
end
