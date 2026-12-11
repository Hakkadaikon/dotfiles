local mytreesitter = {}

--- @type string[]
mytreesitter.parsers = {
  "c",
  "cpp",
  "rust",
  "go",
  "vim",
  "lua",
  "java",
  "terraform",
  "php",
  "typescript",
  "javascript",
  "markdown",
  "bash",
  "fish",
}

function mytreesitter.setup()
  vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("my.treesitter", {}),
    pattern = "*",
    callback = function()
      -- Silent when the filetype has no parser.
      pcall(vim.treesitter.start)
    end,
  })

  -- Install parsers only when a user is looking at the session, never in
  -- headless runs (tests, scripts).
  if #vim.api.nvim_list_uis() > 0 then
    require("nvim-treesitter").install(mytreesitter.parsers)
  end
end

return mytreesitter
