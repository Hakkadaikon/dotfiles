local M = {}

M.run = function()
  vim.cmd(":QuickRun")
end

-- Used as an expr mapping: the return value is typed as keys, so the
-- sweep's own return value must not leak.
M.cleanup = function()
  if vim.fn["quickrun#is_running"]() == 1 then
    vim.fn["quickrun#sweep_sessions"]()
    return ""
  end
  return "<C-c>"
end

return M
