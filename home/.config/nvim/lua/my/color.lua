local mycolor = {}

function mycolor.setup()
  vim.opt.termguicolors = true -- Enable terminal GUI colors
  vim.opt.winblend = 0
  vim.opt.pumblend = 0

  vim.api.nvim_set_hl(0, "LineAdove", { fg = "#ffe5b4" })
  vim.api.nvim_set_hl(0, "NonText", { fg = "#565f89" })
  vim.api.nvim_set_hl(0, "Whitespace", { fg = "#565f89" })

  -- Set after the colorscheme: tokyonight defines its own LspReference*.
  local reference_hl =
    { underline = true, fg = "#A00000", bg = "#104040", ctermfg = 1, ctermbg = 8, cterm = { underline = true } }
  vim.api.nvim_set_hl(0, "LspReferenceText", reference_hl)
  vim.api.nvim_set_hl(0, "LspReferenceRead", reference_hl)
  vim.api.nvim_set_hl(0, "LspReferenceWrite", reference_hl)
end

return mycolor
