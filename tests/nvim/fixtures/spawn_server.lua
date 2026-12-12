-- Starts (and immediately stops) a real process through the guarded
-- vim.lsp.rpc.start seam; pre.lua must turn this into a non-zero exit.
local client = vim.lsp.rpc.start({ "cat" }, {})
client.terminate()
print(vim.json.encode({ spawned = true }))
