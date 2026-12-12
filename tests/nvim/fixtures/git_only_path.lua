-- Returns a function that runs fn with $PATH reduced to a temp directory
-- containing only a symlink to the real git: server binaries become
-- invisible while gitsigns (and everything else needing git) keeps working.
return function(fn)
  local git = vim.fn.exepath("git")
  assert(git ~= "", "git not found on PATH")
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  assert(vim.uv.fs_symlink(git, dir .. "/git"))
  local path = vim.env.PATH
  vim.env.PATH = dir
  local run_ok, err = pcall(fn)
  vim.env.PATH = path
  if not run_ok then
    error(err, 0)
  end
end
