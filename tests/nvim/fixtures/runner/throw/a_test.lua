test("throws", function()
  error("boom")
end)

test("after throw passes", function()
  ok(true)
end)
