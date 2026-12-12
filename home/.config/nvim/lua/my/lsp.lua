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
  "bashls",
  "tsc", -- TypeScript 7's native server; prefers the project's own tsc >= 7
  "ty",
  "ruff",
  "nixd",
  "fish_lsp",
  "marksman",
  "jsonls",
  "yamlls",
  "tombi",
}

--- Puts mise's shims (where the servers live) on PATH, so they are found
--- whichever shell started Neovim. Resolves the data dir as mise does.
function mylsp.add_mise_shims()
  local data = vim.env.MISE_DATA_DIR
    or vim.fs.joinpath(vim.env.XDG_DATA_HOME or vim.fs.joinpath(vim.env.HOME, ".local/share"), "mise")
  local shims = vim.fs.joinpath(data, "shims")
  local path = vim.env.PATH or ""
  if vim.fn.isdirectory(shims) == 1 and not vim.tbl_contains(vim.split(path, ":", { plain = true }), shims) then
    vim.env.PATH = shims .. ":" .. path
  end
end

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
  local lua_markers = vim.lsp.config.lua_ls.root_markers
  vim.lsp.config("lua_ls", {
    -- lua_ls publishes no diagnostics without a root. Resolve symlinks first
    -- (~/.config/nvim links into this repo), else use the file's directory,
    -- but never $HOME: lua_ls would scan all of it.
    root_dir = function(bufnr, on_dir)
      local path = vim.uv.fs_realpath(vim.api.nvim_buf_get_name(bufnr))
      if not path then
        return
      end
      local root = vim.fs.root(path, lua_markers) or vim.fs.dirname(path)
      if root ~= vim.uv.fs_realpath(vim.env.HOME or "") then
        on_dir(root)
      end
    end,
    settings = {
      Lua = {
        runtime = { version = "LuaJIT" },
        workspace = { library = { vim.env.VIMRUNTIME }, checkThirdParty = false },
      },
    },
  })
  mylsp.add_mise_shims()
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
