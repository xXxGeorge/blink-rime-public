local token = require("blink-rime.token")

local M = {}

local function assert_eq(actual, expected, message)
  if actual ~= expected then
    error(("%s: expected %s, got %s"):format(message, vim.inspect(expected), vim.inspect(actual)))
  end
end

function M.run()
  local matched = token.get_before_cursor("nihao", 5, "[A-Za-z']+$")
  assert(matched ~= nil, "expected token match for pure latin input")
  assert_eq(matched.text, "nihao", "pure latin token text")
  assert_eq(matched.start_col, 0, "pure latin token start")
  assert_eq(matched.end_col, 5, "pure latin token end")

  matched = token.get_before_cursor("你好xiansheng", #"你好xiansheng", "[A-Za-z']+$")
  assert(matched ~= nil, "expected token match after hanzi prefix")
  assert_eq(matched.text, "xiansheng", "hanzi prefix token text")

  matched = token.get_before_cursor("你好,", #"你好,", "[A-Za-z']+$")
  assert_eq(matched, nil, "punctuation suffix should not match token")
end

return M
