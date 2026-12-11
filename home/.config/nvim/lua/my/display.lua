local mydisplay = {}

function mydisplay.setup()
  vim.opt.number = true -- Show line number
  vim.opt.relativenumber = true -- Show relative line number
  vim.opt.cursorline = true -- Highlight selected line

  vim.opt.list = true -- Show control characters
  vim.opt.listchars = { -- Define control characters for display
    tab = "»-",
    trail = "-",
    eol = "↲",
    extends = "»",
    precedes = "«",
    nbsp = "%",
  }

  vim.opt.cmdheight = 2 -- Number of lines the message display field
end

return mydisplay
