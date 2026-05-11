local M = {}

function M.apply_candidate(bufnr, row, token, candidate)
  local consumed = candidate.consumed_text_length or #token.text
  local suffix = token.text:sub(consumed + 1)
  local insert_text = (candidate.text or "") .. suffix

  vim.api.nvim_buf_set_text(bufnr, row, token.start_col, row, token.end_col, { insert_text })

  local current_win = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_is_valid(current_win) and vim.api.nvim_win_get_buf(current_win) == bufnr then
    vim.api.nvim_win_set_cursor(current_win, { row + 1, token.start_col + #insert_text })
  end
end

return M
