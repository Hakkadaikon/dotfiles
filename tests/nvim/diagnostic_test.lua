-- Diagnostics: no built-in virtual text, g]/g[ jump without deprecated APIs,
-- tiny-inline-diagnostic draws the inline text.
local ns = vim.api.nvim_create_namespace("test-diag")
local fake = dofile("tests/nvim/fixtures/fake_lsp.lua")

local function two_diagnostics()
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "a", "b", "c", "d" })
  vim.diagnostic.set(ns, 0, { { lnum = 1, col = 0, message = "one" }, { lnum = 3, col = 0, message = "two" } })
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
end

test("diagnostics virtual text is off", function()
  eq(false, vim.diagnostic.config().virtual_text)
end)

test("g] and g[ jump between diagnostics", function()
  two_diagnostics()
  local before = #deprecations
  feed("g]")
  eq(2, vim.api.nvim_win_get_cursor(0)[1])
  feed("g]")
  eq(4, vim.api.nvim_win_get_cursor(0)[1])
  feed("g[")
  eq(2, vim.api.nvim_win_get_cursor(0)[1])
  eq(before, #deprecations)
end)

test("diagnostic jump with no diagnostics is silent", function()
  -- "silent" means no error; the built-in "No more valid diagnostics to move
  -- to" warning is allowed.
  vim.v.errmsg = ""
  feed("g]")
  feed("g[")
  eq("", vim.v.errmsg)
  eq({ 1, 0 }, vim.api.nvim_win_get_cursor(0))
end)

test("inline diagnostics are drawn by tiny-inline-diagnostic", function()
  -- The plugin attaches a buffer on LspAttach, so give the buffer a client.
  fake.with_client({}, function()
    two_diagnostics()
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    vim.api.nvim_exec_autocmds("CursorMoved", {})
    local drawn = vim.wait(1000, function()
      for name, id in pairs(vim.api.nvim_get_namespaces()) do
        if name:lower():find("tiny") and #vim.api.nvim_buf_get_extmarks(0, id, 0, -1, {}) > 0 then
          return true
        end
      end
      return false
    end)
    ok(drawn, "no tiny-inline-diagnostic extmark")
    ok(vim.fn.maparg("gx", "n") ~= "")
  end)
end)
