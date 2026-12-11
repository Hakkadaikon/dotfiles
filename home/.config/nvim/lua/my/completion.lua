local mycompletion = {}

--- Insert-mode <CR>: accept the completion when the menu is open, otherwise
--- let mini.pairs handle the newline (closing symbol on its own line).
--- @return string
function mycompletion.enter()
  if vim.fn.pumvisible() == 0 then
    return require("mini.pairs").cr()
  end
  local key = vim.fn.complete_info({ "selected" }).selected == -1 and "<C-n><C-y>" or "<C-y>"
  return vim.keycode(key)
end

function mycompletion.setup()
  local mapset = require("my.lib.mapset").mapset

  vim.o.autocomplete = true
  vim.o.completeopt = "menuone,noselect,popup"

  mapset.i("<C-l>")({
    desc = "Trigger completion",
    function()
      if next(vim.lsp.get_clients({ bufnr = 0, method = "textDocument/completion" })) then
        vim.lsp.completion.get()
      else
        vim.api.nvim_feedkeys(vim.keycode("<C-x><C-n>"), "n", false)
      end
    end,
  })

  require("mini.pairs").setup()

  -- After mini.pairs so this <CR> wins. enter() already returns raw keycodes.
  mapset.i("<CR>")({
    desc = "Accept completion or newline",
    expr = true,
    replace_keycodes = false,
    mycompletion.enter,
  })
end

return mycompletion
