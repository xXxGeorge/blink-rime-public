local text_edit = require("blink-rime.text_edit")

local M = {}

local function assert_eq(actual, expected, message)
  if actual ~= expected then
    error(("%s: expected %s, got %s"):format(message, vim.inspect(expected), vim.inspect(actual)))
  end
end

function M.run()
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "nihaoxiongdi" })

  local original_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(original_win, bufnr)

  text_edit.apply_candidate(bufnr, 0, {
    text = "nihaoxiongdi",
    start_col = 0,
    end_col = 12,
  }, {
    text = "你好",
    consumed_text_length = 5,
  })

  local line = vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1]
  assert_eq(line, "你好xiongdi", "partial replacement keeps suffix")

  local cursor = vim.api.nvim_win_get_cursor(original_win)
  assert_eq(cursor[1], 1, "cursor row after replacement")
  assert_eq(cursor[2], 12, "cursor col after replacement")
end

return M
