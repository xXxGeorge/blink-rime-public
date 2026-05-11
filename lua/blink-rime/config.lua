local M = {}

local defaults = {
  enabled = true,
  debug = false,
  trigger = {
    min_keyword_length = 1,
    max_keyword_length = 64,
    keyword_pattern = "[A-Za-z']+$",
  },
  helper = {
    socket_path = nil,
    executable = nil,
    auto_start = true,
    schema_id = nil,
    shared_data_dir = nil,
    user_data_dir = nil,
  },
  session = {
    reset_on_cursor_moved = true,
    reset_on_insert_leave = true,
  },
  context = {
    markdown_inline_code = true,
    markdown_fenced_code_block = true,
  },
  completion = {
    preselect_first = false,
    show_comment = true,
    max_items = 5,
  },
}

local state = vim.deepcopy(defaults)

function M.get_defaults()
  return vim.deepcopy(defaults)
end

function M.get()
  return state
end

function M.setup(opts)
  state = vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})
  return state
end

return M
