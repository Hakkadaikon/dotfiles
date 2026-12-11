-- Loaded with --cmd before the config. Pretends one UI is attached so the
-- config takes its "a user is looking at this session" code paths.
vim.api.nvim_list_uis = function()
  return { { chan = 1, width = 80, height = 24 } }
end
