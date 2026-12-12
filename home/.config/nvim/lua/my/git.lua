local M = {}

function M.setup()
  local gitsigns = require("gitsigns")
  gitsigns.setup({
    on_attach = function(bufnr)
      local mapset = require("my.lib.mapset").mapset
      local function nav(key, direction)
        return function()
          -- In a diff window the built-in ]c/[c jump must win (gitsigns README).
          if vim.wo.diff then
            vim.cmd.normal({ key, bang = true })
          else
            gitsigns.nav_hunk(direction)
          end
        end
      end
      mapset.n("]c")({ desc = "Next hunk", nav("]c", "next"), buffer = bufnr })
      mapset.n("[c")({ desc = "Previous hunk", nav("[c", "prev"), buffer = bufnr })
      mapset.n("<leader>hp")({ desc = "Preview hunk", gitsigns.preview_hunk, buffer = bufnr })
      mapset.n("<leader>hs")({ desc = "Stage hunk", gitsigns.stage_hunk, buffer = bufnr })
      mapset.n("<leader>hu")({ desc = "Reset hunk", gitsigns.reset_hunk, buffer = bufnr })
      mapset.xo("ic")({ desc = "Select hunk", gitsigns.select_hunk, buffer = bufnr })
      mapset.xo("ac")({ desc = "Select hunk", gitsigns.select_hunk, buffer = bufnr })
    end,
  })
end

return M
