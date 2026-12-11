local mytabstop = {}

local two_spaces = { tabstop = 2, shiftwidth = 2, expandtab = true }
local four_spaces = { tabstop = 4, shiftwidth = 4, expandtab = true }

local tabstop_settings = {
  c = two_spaces,
  cpp = two_spaces,
  javascript = two_spaces,
  javascriptreact = two_spaces,
  typescript = two_spaces,
  typescriptreact = two_spaces,
  html = two_spaces,
  lua = two_spaces,
  vim = two_spaces,
  bash = two_spaces,
  fish = two_spaces,
  sh = two_spaces,
  ruby = two_spaces,
  cs = four_spaces,
  python = four_spaces,
  rust = four_spaces,
  go = { tabstop = 4, shiftwidth = 4, expandtab = false },
}

local function set_tabstop()
  local ft = vim.bo.filetype
  local config = tabstop_settings[ft]

  -- Follow 'shiftwidth'; ftplugins (python, go) set their own value.
  vim.bo.softtabstop = -1

  if config then
    vim.bo.tabstop = config.tabstop
    vim.bo.shiftwidth = config.shiftwidth
    vim.bo.expandtab = config.expandtab
  else
    -- default setting
    vim.bo.tabstop = 4
    vim.bo.shiftwidth = 4
    vim.bo.expandtab = true
  end
end

function mytabstop.setup()
  vim.opt.tabstop = 4
  vim.opt.shiftwidth = 4
  vim.opt.expandtab = true
  vim.opt.softtabstop = -1 -- follow 'shiftwidth'
  vim.api.nvim_create_autocmd("FileType", { pattern = "*", callback = set_tabstop })
end

return mytabstop
