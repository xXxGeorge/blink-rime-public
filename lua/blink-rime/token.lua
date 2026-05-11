local M = {}

function M.get_before_cursor(line, cursor_col, pattern)
  local prefix = line:sub(1, cursor_col)
  local start_col, end_col = prefix:find(pattern)
  if not start_col or not end_col then
    return nil
  end

  local text = prefix:sub(start_col, end_col)
  return {
    text = text,
    start_col = start_col - 1,
    end_col = end_col,
  }
end

return M
