-- Options, highlights and indentation as observable behavior: the option
-- values the user relies on, highlight groups surviving the colorscheme,
-- and filetype-keyed indentation.
local options = {
  { "autochdir", true },
  { "swapfile", false },
  { "clipboard", "unnamedplus" },
  { "ignorecase", true },
  { "showmatch", true },
  { "matchtime", 1 },
  { "number", true },
  { "relativenumber", true },
  { "cursorline", true },
  { "list", true },
  { "cmdheight", 2 },
  { "termguicolors", true },
}
for _, row in ipairs(options) do
  test("option " .. row[1] .. " is " .. tostring(row[2]), function()
    eq(row[2], vim.o[row[1]])
  end)
end

test("option updatetime is 500", function()
  -- `nvim -l` (the runner's mode) forces 'updatetime' to 1 after the config
  -- runs on this nightly, so the configured value must be read from a child
  -- process started without -l.
  local r = vim
    .system({
      vim.v.progpath,
      "--cmd",
      "luafile tests/nvim/pre.lua", -- guards the child against server spawns
      "--headless",
      "-u",
      vim.fn.stdpath("config") .. "/init.lua",
      "+lua io.stdout:write(vim.o.updatetime)",
      "+qa!",
    }, { text = true, timeout = 60000 })
    :wait()
  eq(0, r.code, r.stderr)
  eq("500", r.stdout)
end)

local listchars = {
  { "tab", "»-" },
  { "trail", "-" },
  { "eol", "↲" },
  { "extends", "»" },
  { "precedes", "«" },
  { "nbsp", "%" },
}
for _, row in ipairs(listchars) do
  test("option listchars." .. row[1] .. " is " .. row[2], function()
    eq(row[2], vim.opt.listchars:get()[row[1]])
  end)
end

local reference = { underline = true, fg = 0xA00000, bg = 0x104040 }
local dim = { fg = 0x565f89 }
local highlights = {
  { "LspReferenceText", reference },
  { "LspReferenceRead", reference },
  { "LspReferenceWrite", reference },
  { "NonText", dim },
  { "Whitespace", dim },
  { "LineAdove", { fg = 0xffe5b4 } },
}
for _, row in ipairs(highlights) do
  test("highlight " .. row[1] .. " keeps its colors", function()
    local hl = vim.api.nvim_get_hl(0, { name = row[1] })
    for key, want in pairs(row[2]) do
      eq(want, hl[key], row[1] .. "." .. key)
    end
  end)
end

-- Setting a filetype on a normal buffer would start that filetype's language
-- server from the host PATH; LSP skips buffers whose buftype is not ""/help
-- (runtime lsp.lua), while the FileType autocmds under test still fire.
local function scratch_with_filetype(ft)
  vim.cmd.enew()
  vim.bo.buftype = "nofile"
  vim.bo.filetype = ft
end

local function assert_indent(width, expandtab)
  eq(width, vim.bo.tabstop, "tabstop")
  eq(width, vim.bo.shiftwidth, "shiftwidth")
  eq(expandtab, vim.bo.expandtab, "expandtab")
  eq(-1, vim.bo.softtabstop, "softtabstop")
end

local two_spaces = {
  "c",
  "cpp",
  "javascript",
  "javascriptreact",
  "typescript",
  "typescriptreact",
  "html",
  "lua",
  "vim",
  "bash",
  "fish",
  "sh",
  "ruby",
}
for _, ft in ipairs(two_spaces) do
  test("filetype " .. ft .. " indents with 2 spaces", function()
    scratch_with_filetype(ft)
    assert_indent(2, true)
  end)
end

for _, ft in ipairs({ "cs", "python", "rust" }) do
  test("filetype " .. ft .. " indents with 4 spaces", function()
    scratch_with_filetype(ft)
    assert_indent(4, true)
  end)
end

test("filetype go indents with 4 tabs", function()
  scratch_with_filetype("go")
  assert_indent(4, false)
end)

test("unknown and empty filetypes use the default indent", function()
  scratch_with_filetype("zzz")
  eq(4, vim.bo.tabstop, "zzz tabstop")
  eq(4, vim.bo.shiftwidth, "zzz shiftwidth")
  eq(true, vim.bo.expandtab, "zzz expandtab")
  vim.cmd.enew()
  eq("", vim.bo.filetype)
  eq(4, vim.bo.tabstop, "empty tabstop")
  eq(4, vim.bo.shiftwidth, "empty shiftwidth")
  eq(true, vim.bo.expandtab, "empty expandtab")
end)
