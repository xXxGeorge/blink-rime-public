local M = {}

local function in_markdown(bufnr)
  local filetype = vim.bo[bufnr].filetype
  return filetype == "markdown" or filetype == "mdx" or filetype == "quarto"
end

local function in_inline_code(line, cursor_col)
  local prefix = line:sub(1, cursor_col)
  local fence_count = 0
  for _ in prefix:gmatch("```") do
    fence_count = fence_count + 1
  end
  if fence_count > 0 then
    return false
  end

  local ticks = 0
  for index = 1, #prefix do
    if prefix:sub(index, index) == "`" and prefix:sub(index - 1, index - 1) ~= "\\" then
      ticks = ticks + 1
    end
  end
  return ticks % 2 == 1
end

local function in_fenced_code_block(bufnr, cursor_row)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, cursor_row + 1, false)
  local fence = nil

  for _, line in ipairs(lines) do
    local marker = line:match("^%s*(```+)") or line:match("^%s*(~~~+)")
    if marker then
      if fence == nil then
        fence = marker:sub(1, 1)
      elseif fence == marker:sub(1, 1) then
        fence = nil
      end
    end
  end

  return fence ~= nil
end

function M.is_blocked(bufnr, cursor_row, cursor_col, line, opts)
  if not in_markdown(bufnr) then
    return false
  end

  if opts.context.markdown_inline_code and in_inline_code(line, cursor_col) then
    return true
  end

  if opts.context.markdown_fenced_code_block and in_fenced_code_block(bufnr, cursor_row) then
    return true
  end

  return false
end

return M
