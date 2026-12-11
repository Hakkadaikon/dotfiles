-- Run with -l after the config: prints what the spies captured as JSON.
print(vim.json.encode(_G.captured or {}))
