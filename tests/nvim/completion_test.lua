-- Built-in completion: options, Enter-to-accept over mini.pairs, and
-- LspAttach enabling vim.lsp.completion only for capable clients.
local function menu(items) -- opens the popup menu with these words, insert mode
  vim.keymap.set("i", "<F5>", function()
    vim.fn.complete(1, items)
  end, { buffer = true })
end

local function lines()
  return vim.api.nvim_buf_get_lines(0, 0, -1, false)
end

local fake = dofile("tests/nvim/fixtures/fake_lsp.lua")

local function completion_autocmds(buf)
  local got, cmds = pcall(vim.api.nvim_get_autocmds, { group = "nvim.lsp.completion_" .. buf, buffer = buf })
  return got and cmds or nil
end

test("completion option autocomplete is set", function()
  eq(true, vim.o.autocomplete)
end)

test("completion option completeopt is set", function()
  for _, v in ipairs({ "menuone", "noselect", "popup" }) do
    ok(vim.o.completeopt:find(v, 1, true), v)
  end
end)

test("completion option ctrl-l is set", function()
  ok(vim.fn.maparg("<C-l>", "i") ~= "")
end)

test("enter accepts the first item when the menu is open", function()
  menu({ "alpha", "beta" })
  feed("i<F5><CR><Esc>")
  eq({ "alpha" }, lines())
end)

test("enter accepts the selected item", function()
  menu({ "alpha", "beta" })
  feed("i<F5><C-n><C-n><CR><Esc>")
  eq({ "beta" }, lines())
end)

test("enter inserts a newline when the menu is closed", function()
  feed("ix<CR>y<Esc>")
  eq({ "x", "y" }, lines())
  vim.cmd("%d")
  feed("i(<CR>x<Esc>")
  eq({ "(", "x", ")" }, vim.tbl_map(vim.trim, lines()))
end)

test("typing an open paren inserts the pair", function()
  feed("i(<Esc>")
  eq({ "()" }, lines())
end)

test("lsp attach enables completion for capable clients", function()
  fake.with_client({ completionProvider = { triggerCharacters = { "." } } }, function(buf)
    -- Core assigns the Lua function itself on this nightly, not a string name.
    eq(vim.lsp.omnifunc, vim.bo[buf].omnifunc)
    local cmds = completion_autocmds(buf)
    ok(cmds and #cmds > 0, "no autocmd in the lsp completion augroup")
    local get_ok, get_err = pcall(vim.lsp.completion.get)
    ok(get_ok, tostring(get_err))
  end)
end)

test("lsp attach skips clients without completion", function()
  vim.v.errmsg = ""
  fake.with_client({}, function(buf)
    eq("", vim.v.errmsg)
    eq(nil, completion_autocmds(buf))
  end)
end)
