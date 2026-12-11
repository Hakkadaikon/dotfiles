test("tests run in an isolated data directory", function()
  for _, what in ipairs({ "data", "state", "cache" }) do
    local p = vim.fn.stdpath(what)
    ok(p:find("dotfiles-nvim-test", 1, true), what .. " is not isolated: " .. p)
    ok(not vim.startswith(p, vim.env.HOME .. "/.local"), what .. " points into ~/.local")
  end
end)
test("tests load the config from the repository", function()
  eq(repo .. "/home/.config/nvim", vim.fn.stdpath("config"))
  local src = debug.getinfo(require("my.init").setup, "S").source
  ok(src:find(repo .. "/home/.config/nvim/lua/my/", 1, true), src)
end)
