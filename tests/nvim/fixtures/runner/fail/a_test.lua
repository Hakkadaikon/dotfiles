test("passes", function()
  ok(true)
end)

test("eq fails", function()
  eq(1, 2)
end)

test("eq fails with a message", function()
  eq(1, 2, "custom")
end)

test("ok fails", function()
  ok(false)
end)

test("ok fails with a message", function()
  ok(false, "custom")
end)
