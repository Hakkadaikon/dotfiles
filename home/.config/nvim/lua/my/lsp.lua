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
  -- Neovim's runtime as the library, so `vim` is a known global.
  vim.lsp.config("lua_ls", {
    settings = {
      Lua = {
        runtime = { version = "LuaJIT" },
        workspace = { library = { vim.env.VIMRUNTIME }, checkThirdParty = false },
      },
    },
  })
  vim.lsp.enable(mylsp.servers)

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
