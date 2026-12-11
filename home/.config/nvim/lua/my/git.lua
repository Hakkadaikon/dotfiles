local M = {}

function M.setup()
  local gitsigns = require("gitsigns")
  gitsigns.setup({
    on_attach = function(bufnr)
      local mapset = require("my.lib.mapset").mapset
      local function nav(direction)
        return function()
          gitsigns.nav_hunk(direction)
        end
      end
      mapset.n("]c")({ desc = "Next hunk", nav("next"), buffer = bufnr })
      mapset.n("[c")({ desc = "Previous hunk", nav("prev"), buffer = bufnr })
      mapset.n("<leader>hp")({ desc = "Preview hunk", gitsigns.preview_hunk, buffer = bufnr })
      mapset.n("<leader>hs")({ desc = "Stage hunk", gitsigns.stage_hunk, buffer = bufnr })
      mapset.n("<leader>hu")({ desc = "Reset hunk", gitsigns.reset_hunk, buffer = bufnr })
      mapset.xo("ic")({ desc = "Select hunk", gitsigns.select_hunk, buffer = bufnr })
      mapset.xo("ac")({ desc = "Select hunk", gitsigns.select_hunk, buffer = bufnr })
    end,
  })
end

return M
