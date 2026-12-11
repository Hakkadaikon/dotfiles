-- Keymaps: the user's layout, split behavior, quickrun ctrl-c, and the
-- vfiler explorer entry points.
local function has_map(lhs, mode)
  return vim.fn.maparg(lhs, mode) ~= "" or vim.fn.maparg(lhs, mode, false, true).callback ~= nil
end

for _, mode in ipairs({ "x", "o" }) do
  test(("keymap %s m exists"):format(mode), function()
    ok(has_map("m", mode))
  end)
end

-- stylua: ignore
local normal_lhs = {
  "gx", "gh", "gf", "gr", "qd", "qD", "gi", "gj", "gn", "ga", "ge", "g]", "g[",
  "<C-j>", "<C-k>", "tt", "sa", "<ESC>", "q", "<C-c>", "<C-e>", "s*", "s<Space>",
  "pd", "pc", "pu", "gt", "tn", "ts", "tv", "td",
}
for _, lhs in ipairs(normal_lhs) do
  test(("keymap n %s exists"):format(lhs), function()
    ok(has_map(lhs, "n"))
  end)
end

for _, lhs in ipairs({ "tn", "ts", "tv", "td" }) do
  test(("insert mode has no %s map"):format(lhs), function()
    eq("", vim.fn.maparg(lhs, "i"))
  end)
end

local function two_window_positions()
  local wins = vim.api.nvim_tabpage_list_wins(0)
  eq(2, #wins, "expected two windows")
  return vim.api.nvim_win_get_position(wins[1]), vim.api.nvim_win_get_position(wins[2])
end

test("ts splits side by side", function()
  feed("ts")
  local a, b = two_window_positions()
  eq(a[1], b[1], "expected equal rows")
  ok(a[2] ~= b[2], "expected different columns")
end)

test("tv splits stacked", function()
  feed("tv")
  local a, b = two_window_positions()
  eq(a[2], b[2], "expected equal columns")
  ok(a[1] ~= b[1], "expected different rows")
end)

test("ts is described as Vertical split", function()
  eq("Vertical split", vim.fn.maparg("ts", "n", false, true).desc)
end)

test("tv is described as Horizontal split", function()
  eq("Horizontal split", vim.fn.maparg("tv", "n", false, true).desc)
end)

test("gcc toggles a line comment", function()
  vim.bo.filetype = "lua"
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "local x = 1" })
  feed("gcc")
  eq({ "-- local x = 1" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
  feed("gcc")
  eq({ "local x = 1" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
end)

test("ctrl-c with no quickrun session is silent", function()
  vim.v.errmsg = ""
  feed("<C-c>")
  eq("", vim.v.errmsg)
  eq(1, vim.fn.maparg("<C-c>", "n", false, true).expr)
end)

test("ctrl-c sweeps a running quickrun session", function()
  local swept = false
  local running = 1
  vim.fn["quickrun#is_running"] = function()
    return running
  end
  vim.fn["quickrun#sweep_sessions"] = function()
    swept = true
    return 0
  end
  local run_ok, err = pcall(function()
    eq("", require("my.lib.quickrun").cleanup())
    ok(swept, "sweep_sessions was not called")
    running = 0
    eq("<C-c>", require("my.lib.quickrun").cleanup())
  end)
  vim.fn["quickrun#is_running"] = nil
  vim.fn["quickrun#sweep_sessions"] = nil
  if not run_ok then
    error(err, 0)
  end
end)

local function with_fake_vfiler(fn)
  local saved = package.loaded["vfiler"]
  local captured = {}
  package.loaded["vfiler"] = {
    start = function(path, opts)
      captured.path, captured.opts = path, opts
    end,
  }
  local run_ok, err = pcall(fn, captured)
  package.loaded["vfiler"] = saved
  if not run_ok then
    error(err, 0)
  end
end

local function explorer_opened_at(captured, path)
  eq(path, captured.path)
  eq("left", captured.opts.options.layout)
  eq(40, captured.opts.options.width)
end

test("explorer opens at the file's directory", function()
  local cwd = vim.fn.getcwd()
  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp .. "/a", "p")
  vim.fn.writefile({}, tmp .. "/a/file.txt")
  vim.cmd.edit(tmp .. "/a/file.txt")
  with_fake_vfiler(function(captured)
    require("my.lib.vfiler").open()
    explorer_opened_at(captured, tmp .. "/a")
  end)
  vim.cmd.cd(cwd)
end)

test("explorer opens at cwd for an unnamed buffer", function()
  local cwd = vim.fn.getcwd()
  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp .. "/b", "p")
  vim.cmd.cd(tmp .. "/b")
  with_fake_vfiler(function(captured)
    require("my.lib.vfiler").open()
    explorer_opened_at(captured, tmp .. "/b")
  end)
  vim.cmd.cd(cwd)
end)

test("explorer opens at a directory buffer's path", function()
  local cwd = vim.fn.getcwd()
  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp .. "/c", "p")
  vim.cmd.edit(tmp .. "/c")
  with_fake_vfiler(function(captured)
    require("my.lib.vfiler").open()
    explorer_opened_at(captured, tmp .. "/c")
  end)
  vim.cmd.cd(cwd)
end)

test("opening a directory raises no error", function()
  local cwd = vim.fn.getcwd()
  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp, "p")
  vim.cmd.messages("clear")
  vim.v.errmsg = ""
  vim.cmd.edit(tmp)
  eq("", vim.v.errmsg)
  local messages = vim.api.nvim_exec2("messages", { output = true }).output
  ok(not messages:match("E%d+:"), messages)
  vim.cmd.cd(cwd)
end)
