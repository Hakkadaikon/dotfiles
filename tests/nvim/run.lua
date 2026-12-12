-- Dependency-free test runner. Loaded with `-l tests/nvim/run.lua <dir>`
-- after the config, so VimEnter has already fired (see "Test harness
-- contract" in docs/superpowers/plans/2026-12-11-nvim-modernize.md).
local dir = _G.arg[1]

_G.repo = vim.fn.getcwd()

local registered = {}

function _G.test(name, fn)
  table.insert(registered, { name = name, fn = fn })
end

function _G.eq(expected, actual, msg)
  if not vim.deep_equal(expected, actual) then
    error(
      string.format(
        "%sexpected: %s\nactual: %s",
        msg and (msg .. "\n") or "",
        vim.inspect(expected),
        vim.inspect(actual)
      ),
      0
    )
  end
end

function _G.ok(cond, msg)
  if not cond then
    error(msg or "assertion failed", 0)
  end
end

function _G.feed(keys)
  vim.api.nvim_feedkeys(vim.keycode(keys), "xt", false)
end

function _G.child(cmd_files, script)
  -- pre.lua first, so every child is guarded against server spawns too.
  local cmd = { vim.v.progpath, "--cmd", "luafile tests/nvim/pre.lua" }
  for _, f in ipairs(cmd_files) do
    table.insert(cmd, "--cmd")
    table.insert(cmd, "luafile " .. f)
  end
  vim.list_extend(cmd, { "-u", vim.fn.stdpath("config") .. "/init.lua", "--headless", "-l", script })
  local result = vim.system(cmd, { text = true, timeout = 60000 }):wait()
  if result.code ~= 0 then
    error(string.format("child exited %d\nstderr: %s\nstdout: %s", result.code, result.stderr, result.stdout), 0)
  end
  local decode_ok, decoded = pcall(vim.json.decode, result.stdout)
  if not decode_ok then
    error(
      string.format(
        "child stdout is not valid JSON: %s\nstderr: %s\nstdout: %s",
        tostring(decoded),
        result.stderr,
        result.stdout
      ),
      0
    )
  end
  return decoded
end

-- Captured before any test runs, per the contract.
_G.startup = {
  errmsg = vim.v.errmsg,
  messages = vim.api.nvim_exec2("messages", { output = true }).output,
}

-- A broken startup (e.g. plugins could not be installed) would fail most
-- tests slowly and noisily; fail fast with the real cause instead.
if _G.startup.errmsg ~= "" then
  print("startup failed: " .. _G.startup.errmsg)
  print(_G.startup.messages)
  os.exit(1)
end

-- Between tests: wipe all buffers except one empty one, close extra windows
-- and tabs, leave insert mode, and restore the working directory ('autochdir'
-- is set by the config, so editing a file moves cwd even on a failing test).
local function cleanup()
  vim.cmd("stopinsert")
  -- silent: both report "Already only one tab page/window" otherwise.
  vim.cmd("silent tabonly")
  vim.cmd("silent only")
  vim.cmd("enew")
  local keep = vim.api.nvim_get_current_buf()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if buf ~= keep then
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
  end
  vim.cmd.cd(_G.repo)
end

local passed, failed = 0, 0

local files = vim.fn.sort(vim.fn.globpath(dir, "*_test.lua", false, true))
for _, f in ipairs(files) do
  local chunk, load_err = loadfile(f)
  local run_ok, err
  if chunk then
    run_ok, err = pcall(chunk)
  else
    run_ok, err = false, load_err
  end
  if not run_ok then
    print("not ok - " .. vim.fn.fnamemodify(f, ":t") .. ": " .. tostring(err))
    failed = failed + 1
  end
end

-- Runs after every file has loaded (so load-time snapshots, like
-- plugins_test.lua's startup_deprecations, still describe the real startup
-- state) but before the first test: an argument-less start opens the
-- non-modifiable mini.starter buffer, so a lone test file's first test would
-- otherwise see different state than every other test.
cleanup()

for _, t in ipairs(registered) do
  local run_ok, err = xpcall(t.fn, function(e)
    return debug.traceback(e, 2)
  end)
  if run_ok then
    print("ok - " .. t.name)
    passed = passed + 1
  else
    print("not ok - " .. t.name .. ": " .. tostring(err))
    failed = failed + 1
  end
  cleanup()
end

-- Harness contract: no test may start an external language server (pre.lua
-- records every spawn in `lsp_spawns`). Reported as one extra result line.
if #_G.lsp_spawns == 0 then
  print("ok - no external language server was started")
  passed = passed + 1
else
  print("not ok - no external language server was started: " .. table.concat(_G.lsp_spawns, ", "))
  failed = failed + 1
end

print(string.format("%d passed, %d failed", passed, failed))
os.exit((#registered > 0 and failed == 0) and 0 or 1)
