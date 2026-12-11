local myplugins = {}

--- @type vim.pack.Spec[]
myplugins.specs = {
  { src = "https://github.com/neovim/nvim-lspconfig" },
  { src = "https://github.com/mason-org/mason.nvim" },
  { src = "https://github.com/mason-org/mason-lspconfig.nvim" },
  { src = "https://github.com/nvim-mini/mini.pairs" },
  { src = "https://github.com/lewis6991/gitsigns.nvim" },
  { src = "https://github.com/nvim-mini/mini.starter" },
  { src = "https://github.com/nvim-treesitter/nvim-treesitter", version = "main" },
  { src = "https://github.com/folke/tokyonight.nvim" },
  { src = "https://github.com/obaland/vfiler.vim" },
  { src = "https://github.com/tpope/vim-fugitive" },
  { src = "https://github.com/sindrets/diffview.nvim" },
  { src = "https://github.com/thinca/vim-quickrun" },
  { src = "https://github.com/haya14busa/vim-edgemotion" },
  { src = "https://github.com/github/copilot.vim" },
  { src = "https://github.com/nvim-telescope/telescope.nvim" },
  { src = "https://github.com/nvim-lua/plenary.nvim" },
  { src = "https://github.com/atusy/treemonkey.nvim" },
  { src = "https://github.com/andersevenrud/nvim_context_vt" },
  { src = "https://github.com/WilliamHsieh/overlook.nvim" },
  { src = "https://github.com/rachartier/tiny-inline-diagnostic.nvim" },
  { src = "https://github.com/rachartier/tiny-code-action.nvim" },
  { src = "https://github.com/scrooloose/vim-slumlord" },
}

function myplugins.setup()
  vim.pack.add(myplugins.specs, { confirm = false })
end

return myplugins
