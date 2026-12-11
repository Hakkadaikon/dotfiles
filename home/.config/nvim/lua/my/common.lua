local mycommon = {}

function mycommon.setup()
  vim.opt.autochdir = true -- Change to the directory of open files
  vim.opt.swapfile = false -- Don't create swap file
  vim.opt.errorbells = false -- Beep suppression at the time of error
  vim.opt.history = 10000 -- Number of saved vim command execution histories
  vim.opt.clipboard = "unnamedplus" -- Copy and paste between vim and other applications

  vim.opt.spell = true -- Spell checking
  vim.opt.spelllang = "en,cjk" -- Skip CJK text, check English
  vim.opt.spelloptions = "camel" -- Treat camelCase parts as separate words

  -- Empty *.tf files are terraform, not TinyFugue (vim.filetype's detect.tf).
  vim.g.filetype_tf = "terraform"

  -- Highlight the yanked range (vim.hl.hl_op replaces the deprecated
  -- vim.hl.on_yank on this nightly).
  vim.api.nvim_create_autocmd("TextYankPost", {
    group = vim.api.nvim_create_augroup("my.yank", {}),
    callback = function()
      vim.hl.hl_op()
    end,
  })
end

return mycommon
