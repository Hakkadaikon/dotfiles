local mylsp = {}

--- @type string[]
mylsp.servers = {
  "rust_analyzer",
  "gopls",
  "vimls",
  "lua_ls",
  "terraformls",
  "clangd",
  "intelephense",
}

function mylsp.setup()
  vim.lsp.config("clangd", {
    cmd = {
      "clangd",
      "--background-index",
      "--clang-tidy",
      "--completion-style=detailed",
    },
  })
  vim.lsp.config("intelephense", {
    settings = {
      intelephense = {
        environment = {
          phpVersion = "8.2",
        },
      },
    },
  })
  vim.lsp.enable(mylsp.servers)

  require("mason").setup()
  require("mason-lspconfig").setup({
    -- Install servers only when a user is looking at the session, never in
    -- headless runs (tests, scripts).
    ensure_installed = #vim.api.nvim_list_uis() > 0 and mylsp.servers or {},
    automatic_enable = false,
  })

  vim.diagnostic.config({ virtual_text = false })

  -- Built-in LSP completion, auto-triggered on the server's trigger characters.
  vim.api.nvim_create_autocmd("LspAttach", {
    group = vim.api.nvim_create_augroup("my.lsp", {}),
    callback = function(ev)
      local client = assert(vim.lsp.get_client_by_id(ev.data.client_id))
      if client:supports_method("textDocument/completion") then
        vim.lsp.completion.enable(true, client.id, ev.buf, { autotrigger = true })
      end
    end,
  })

  vim.o.updatetime = 500
end

return mylsp
