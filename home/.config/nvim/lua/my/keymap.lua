local mykeymap = {}

-- LSP key bindings
function mykeymap.setup()
  local mapset = require("my/lib/mapset").mapset
  local quickrun = require("my/lib/quickrun")
  local vfiler = require("my/lib/vfiler")
  local treemonkey = require("my/lib/treemonkey")
  local favorite_buffer = require("my/lib/favorite_buffer")
  local overlook = require("overlook.api")

  mapset.xo("m")({ desc = "Treemonkey select", treemonkey.select })
  mapset.n("gx")({ desc = "Tiny code action", require("tiny-code-action").code_action })
  mapset.n("gh")({ desc = "LSP hover", vim.lsp.buf.hover })
  mapset.n("gf")({ desc = "LSP formatting", vim.lsp.buf.format })
  mapset.n("gr")({ desc = "LSP references", vim.lsp.buf.references })
  mapset.n("qd")({ desc = "LSP go to definition", vim.lsp.buf.definition })
  mapset.n("qD")({ desc = "LSP go to declaration", vim.lsp.buf.declaration })
  mapset.n("gi")({ desc = "LSP go to implementation", vim.lsp.buf.implementation })
  mapset.n("gj")({ desc = "LSP go to type definition", vim.lsp.buf.type_definition })
  mapset.n("gn")({ desc = "LSP rename", vim.lsp.buf.rename })
  mapset.n("ga")({ desc = "LSP code action", vim.lsp.buf.code_action })
  mapset.n("ge")({ desc = "Show diagnostics", vim.diagnostic.open_float })
  -- Keeps the float that the removed goto_next/goto_prev used to open.
  local function diagnostic_jump(count)
    return function()
      vim.diagnostic.jump({
        count = count,
        on_jump = function(_, bufnr)
          vim.diagnostic.open_float({ bufnr = bufnr, scope = "cursor", focus = false })
        end,
      })
    end
  end
  mapset.n("g]")({ desc = "Next diagnostic", diagnostic_jump(1) })
  mapset.n("g[")({ desc = "Previous diagnostic", diagnostic_jump(-1) })
  mapset.n("<C-j>")({ desc = "Edge motion down", "<Plug>(edgemotion-j)" })
  mapset.n("<C-k>")({ desc = "Edge motion up", "<Plug>(edgemotion-k)" })
  mapset.n("tt")({ desc = "QuickRun", quickrun.run })
  mapset.n("sa")({ desc = "Startify", ":Startify<CR>" })
  mapset.n("<ESC>")({ desc = "Clear Highlight", ":nohlsearch<CR>" })
  mapset.n("q")({ desc = "Clear Highlight", ":nohlsearch<CR>" })
  mapset.n("<C-c>")({ desc = "QuickRun session cleanup", quickrun.cleanup })
  mapset.n("<C-e>")({ desc = "Start vfiler explorer", vfiler.open })
  mapset.n("s*")({ desc = "Register favorite buffer", favorite_buffer.register })
  mapset.n("s<Space>")({ desc = "Set the favorite buffer if exists", favorite_buffer.jump })

  mapset.n("pd")({ desc = "Overlook: Peek definition", overlook.peek_definition })
  mapset.n("pc")({ desc = "Overlook: Close all popup", overlook.close_all })
  mapset.n("pu")({ desc = "Overlook: Restore popup", overlook.restore_popup })

  mapset.n("gt")({ desc = "toggle tab", ":tabnext<CR>" })
  mapset.n("tn")({ desc = "New tab", ":tabnew<CR>" })
  mapset.i("tn")({ desc = "New tab", ":<ESC>tabnew<CR>" })
  mapset.n("ts")({ desc = "Split tab", ":vsplit<CR>" })
  mapset.i("ts")({ desc = "Split tab", ":<ESC>vsplit<CR>" })
  mapset.n("tv")({ desc = "Vsplit tab", ":split<CR>" })
  mapset.i("tv")({ desc = "Vsplit tab", ":<ESC>vsplit<CR>" })
  mapset.n("td")({ desc = "Close pain", ":close<CR>" })
  mapset.i("td")({ desc = "Close pain", ":<ESC>close<CR>" })
end

return mykeymap
