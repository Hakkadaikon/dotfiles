-- In-process fake LSP server (see :help vim.lsp.rpc): replies to initialize
-- with the given capabilities and ignores every other request.
local M = {}

-- Methods the fake server received, oldest first; reset by with_client.
M.requests = {}

local function cmd(capabilities)
  return function(dispatchers)
    local closing = false
    return {
      request = function(method, _, callback)
        table.insert(M.requests, method)
        if method == "initialize" then
          callback(nil, { capabilities = capabilities })
        elseif method == "shutdown" then
          callback(nil, nil)
        end
        return true, 1
      end,
      notify = function(method)
        if method == "exit" then
          dispatchers.on_exit(0, 15)
        end
        return true
      end,
      is_closing = function()
        return closing
      end,
      terminate = function()
        closing = true
        dispatchers.on_exit(0, 15)
      end,
    }
  end
end

-- Starts a fake client attached to the current buffer, waits for the attach,
-- runs fn(buf), and always stops the client before returning.
function M.with_client(capabilities, fn)
  M.requests = {}
  local buf = vim.api.nvim_get_current_buf()
  local id = assert(vim.lsp.start({ name = "fake", cmd = cmd(capabilities) }))
  local attached = vim.wait(1000, function()
    local c = vim.lsp.get_client_by_id(id)
    return c ~= nil and c.initialized and c.attached_buffers[buf] or false
  end)
  local run_ok, err = pcall(function()
    assert(attached, "fake client did not attach")
    fn(buf)
  end)
  -- vim.lsp.stop_client() is deprecated in favor of Client:stop().
  local client = vim.lsp.get_client_by_id(id)
  if client then
    client:stop(true)
  end
  vim.wait(1000, function()
    return vim.lsp.get_client_by_id(id) == nil
  end)
  if not run_ok then
    error(err, 0)
  end
end

return M
