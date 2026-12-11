-- Library modules: mapset mode routing and favorite_buffer jumps.
local mapset = require("my.lib.mapset").mapset
local mapset_local = require("my.lib.mapset").mapset_local

local all_modes = { "n", "x", "s", "o", "i", "c", "t" }
local rows = {
  { "n", { "n" } },
  { "x", { "x" } },
  { "o", { "o" } },
  { "i", { "i" } },
  { "c", { "c" } },
  { "s", { "s" } },
  { "t", { "t" } },
  { "nx", { "n", "x" } },
  { "xs", { "x", "s" } },
  { "xo", { "x", "o" } },
  { "nxo", { "n", "x", "o" } },
  { "ic", { "i", "c" } },
}

for _, row in ipairs(rows) do
  local name, modes = row[1], row[2]
  test(("mapset.%s maps mode(s) %s"):format(name, table.concat(modes, " ")), function()
    local lhs = "zz" .. name
    mapset[name](lhs)({ "<Nop>" })
    for _, m in ipairs(modes) do
      ok(vim.fn.maparg(lhs, m) ~= "", "expected a map in mode " .. m)
    end
    for _, m in ipairs(all_modes) do
      if not vim.tbl_contains(modes, m) then
        eq("", vim.fn.maparg(lhs, m), "unexpected map in mode " .. m)
      end
    end
    vim.keymap.del(modes, lhs)
  end)
end

-- Abbreviation pseudo-modes: looked up with maparg's abbreviation flag.
for _, row in ipairs({ { "ia", "i" }, { "ca", "c" } }) do
  local name, lookup = row[1], row[2]
  test(("mapset.%s maps mode(s) %s"):format(name, name), function()
    local lhs = "zz" .. name
    mapset[name](lhs)({ "<Nop>" })
    ok(vim.fn.maparg(lhs, lookup, true) ~= "", "expected an abbreviation in mode " .. lookup)
    vim.keymap.del(name, lhs)
  end)
end

test("mapset_local is buffer local", function()
  mapset_local.n("zzbl")({ "<Nop>" })
  ok(vim.fn.maparg("zzbl", "n") ~= "", "expected a map in the mapping buffer")
  vim.cmd.enew()
  eq("", vim.fn.maparg("zzbl", "n"), "unexpected map in another buffer")
end)

test("an explicit buffer option wins over the local default", function()
  mapset_local.n("zzgl")({ "<Nop>", buffer = false })
  vim.cmd.enew()
  ok(vim.fn.maparg("zzgl", "n") ~= "", "expected a global map")
  vim.keymap.del("n", "zzgl")
end)

test("mapset passes options through", function()
  mapset.n("zzd")({ "<Nop>", desc = "hello" })
  eq("hello", vim.fn.maparg("zzd", "n", false, true).desc)
  vim.keymap.del("n", "zzd")
end)

test("mapset rejects a call without a body", function()
  eq(false, (pcall(mapset.n("zznb"), { desc = "x" })))
end)

local function fresh_favorite()
  package.loaded["my.lib.favorite_buffer"] = nil
  return require("my.lib.favorite_buffer")
end

-- register() notifies; keep the harness output clean and record the messages.
local function with_recorded_notify(fn)
  local saved = vim.notify
  local messages = {}
  vim.notify = function(msg)
    table.insert(messages, msg)
  end
  local run_ok, err = pcall(fn, messages)
  vim.notify = saved
  if not run_ok then
    error(err, 0)
  end
end

test("jump returns to the registered buffer", function()
  local cwd = vim.fn.getcwd()
  local fav = fresh_favorite()
  vim.cmd.edit(vim.fn.tempname())
  local a = vim.api.nvim_get_current_buf()
  with_recorded_notify(function()
    fav.register()
  end)
  vim.cmd.enew()
  fav.jump()
  eq(a, vim.api.nvim_get_current_buf())
  vim.cmd.cd(cwd)
end)

test("jump without a registered buffer is a no-op", function()
  local fav = fresh_favorite()
  local a = vim.api.nvim_get_current_buf()
  fav.jump()
  eq(a, vim.api.nvim_get_current_buf())
end)

test("jump after the buffer is wiped is a no-op", function()
  local cwd = vim.fn.getcwd()
  local fav = fresh_favorite()
  vim.cmd.edit(vim.fn.tempname())
  local a = vim.api.nvim_get_current_buf()
  with_recorded_notify(function()
    fav.register()
  end)
  vim.cmd.enew()
  local b = vim.api.nvim_get_current_buf()
  vim.cmd.bwipeout(a)
  fav.jump()
  eq(b, vim.api.nvim_get_current_buf())
  vim.cmd.cd(cwd)
end)

test("registering again replaces the favorite", function()
  local cwd = vim.fn.getcwd()
  local fav = fresh_favorite()
  with_recorded_notify(function()
    vim.cmd.edit(vim.fn.tempname())
    fav.register()
    vim.cmd.edit(vim.fn.tempname())
    local b = vim.api.nvim_get_current_buf()
    fav.register()
    vim.cmd.enew()
    fav.jump()
    eq(b, vim.api.nvim_get_current_buf())
  end)
  vim.cmd.cd(cwd)
end)

test("registering notifies with the buffer name", function()
  local cwd = vim.fn.getcwd()
  local fav = fresh_favorite()
  vim.cmd.edit(vim.fn.tempname())
  local name = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ":t")
  with_recorded_notify(function(messages)
    fav.register()
    eq(1, #messages)
    ok(messages[1]:find(name, 1, true), "notification does not mention the buffer: " .. messages[1])
  end)
  vim.cmd.cd(cwd)
end)
