local mysearch = {}

function mysearch.setup()
  vim.opt.ignorecase = true -- Case insensitive
  vim.opt.showmatch = true -- Bracket highlighting
  vim.opt.matchtime = 1 -- Time to show bracket highlighting
end

return mysearch
