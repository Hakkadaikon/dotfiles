-- Built-in replacements for editing plugins: yank highlighting, spell
-- checking (camel + cjk), terraform filetype detection, and treesitter
-- highlighting that never errors on a missing parser.
test("yanking highlights the yanked range", function()
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "hello" })
  feed("yy")
  -- vim.hl.hl_op (the nightly's replacement for the deprecated
  -- vim.hl.on_yank) highlights through the "nvim.hl.events" namespace.
  local id = vim.api.nvim_get_namespaces()["nvim.hl.events"]
  ok(id and #vim.api.nvim_buf_get_extmarks(0, id, 0, -1, {}) > 0)
end)

for _, row in ipairs({
  { kind = "a misspelled word", word = "teh", bad = true },
  { kind = "a camelCase identifier", word = "getUserName", bad = false },
  { kind = "japanese text", word = "日本語", bad = false },
}) do
  test("spell check flags " .. row.kind .. " as " .. (row.bad and "bad" or "good"), function()
    eq(row.bad, vim.fn.spellbadword(row.word)[1] ~= "")
  end)
end

test("tf files are detected as terraform", function()
  -- Detection only; editing a real .tf buffer would start terraformls off PATH.
  eq("terraform", vim.filetype.match({ filename = "main.tf" }))
end)

test("treesitter highlighting stays off for a filetype with a parser", function()
  -- A made-up filetype backed by the bundled lua parser: no runtime ftplugin
  -- starts treesitter for it, so only the config could (the bundled
  -- ftplugin/lua.lua starts it on its own for a plain .lua file).
  -- register() has no undo, so the name is unique to this test.
  vim.treesitter.language.register("lua", "myedittest")
  vim.cmd.enew()
  vim.bo.filetype = "myedittest"
  eq(nil, vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()])
end)

test("missing parser is silent", function()
  vim.v.errmsg = ""
  local before = vim.fn.execute("messages")
  vim.cmd.enew()
  -- A filetype with no parser and no runtime ftplugin of its own.
  vim.bo.filetype = "myedittestnoparser"
  eq("", vim.v.errmsg)
  eq(before, vim.fn.execute("messages"))
  eq(nil, vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()])
end)
