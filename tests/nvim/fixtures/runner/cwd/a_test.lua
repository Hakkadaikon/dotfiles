-- The runner must restore the working directory between tests even when a
-- test changes it and then fails before any in-test restore could run.
local start = vim.fn.getcwd()

test("cd then fail", function()
  vim.cmd.cd(vim.fn.fnamemodify(vim.fn.tempname(), ":h"))
  error("boom")
end)

test("cwd is back at the start directory", function()
  eq(start, vim.fn.getcwd())
end)
