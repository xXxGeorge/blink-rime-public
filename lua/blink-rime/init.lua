local config = require("blink-rime.config")
local context = require("blink-rime.context")
local session = require("blink-rime.session")
local token = require("blink-rime.token")

local M = {}
local augroup = nil
local last_line = nil
local last_col = nil
local blink_keyword_patch_applied = false
local blink_provider_patch_applied = false
local blink_list_patch_applied = false
local pending_resume_after_delete = false
local buffer_enabled = {}

local function current_line(bufnr, row)
  return (vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or "")
end

local function normalize_bufnr(bufnr)
  if bufnr == nil or bufnr == 0 then
    return vim.api.nvim_get_current_buf()
  end
  return bufnr
end

local function is_buffer_enabled(bufnr)
  bufnr = normalize_bufnr(bufnr)
  local state = buffer_enabled[bufnr]
  if state == nil then
    return config.get().enabled
  end
  return state
end

local function is_insert_mode()
  local mode = vim.api.nvim_get_mode().mode
  return mode == "i" or mode == "ic"
end

local function apply_blink_keyword_patch()
  if blink_keyword_patch_applied then
    return
  end

  local ok, fuzzy = pcall(require, "blink.cmp.fuzzy")
  if not ok then
    return
  end

  local original = fuzzy.get_keyword_range
  fuzzy.get_keyword_range = function(line, col, range)
    local before = line:sub(1, col)
    local start_col, end_col = before:find("[A-Za-z']+$")
    if not start_col or not end_col then
      return original(line, col, range)
    end

    local start0 = start_col - 1
    local end0 = end_col
    if range == "full" then
      local after = line:sub(col + 1)
      local suffix = after:match("^[A-Za-z']*") or ""
      end0 = end0 + #suffix
    end

    return start0, end0
  end

  blink_keyword_patch_applied = true
end

local function apply_blink_provider_patch()
  if blink_provider_patch_applied then
    return
  end

  local ok, provider = pcall(require, "blink.cmp.sources.lib.provider")
  if not ok then
    return
  end

  local original = provider.should_show_items
  provider.should_show_items = function(self, ctx, items)
    if self.id ~= "blink_rime" then
      return original(self, ctx, items)
    end

    if items == nil or #items == 0 then
      return false
    end

    local opts = config.get()
    local matched = token.get_before_cursor(ctx.line, ctx.cursor[2], opts.trigger.keyword_pattern)
    if not matched then
      return false
    end

    local min_keyword_length = self.config.min_keyword_length(ctx)
    local global_min_keyword_length = 0
    if ctx.trigger.initial_kind ~= "manual" and ctx.trigger.initial_kind ~= "trigger_character" then
      local value = require("blink.cmp.config").sources.min_keyword_length
      global_min_keyword_length = type(value) == "function" and value(ctx) or value
    end
    if min_keyword_length > 0 then
      global_min_keyword_length = min_keyword_length
    end

    if #matched.text < global_min_keyword_length then
      return false
    end

    if self.module.should_show_items ~= nil and not self.module:should_show_items(ctx, items) then
      return false
    end

    if self.config.should_show_items ~= nil and not self.config.should_show_items(ctx, items) then
      return false
    end

    return true
  end

  blink_provider_patch_applied = true
end

local function apply_blink_list_patch()
  if blink_list_patch_applied then
    return
  end

  local ok, list = pcall(require, "blink.cmp.completion.list")
  if not ok then
    return
  end

  local original = list.fuzzy
  list.fuzzy = function(ctx, items_by_source)
    local rime_items = items_by_source.blink_rime
    if rime_items == nil then
      return original(ctx, items_by_source)
    end

    local only_rime = true
    for provider_id, _ in pairs(items_by_source) do
      if provider_id ~= "blink_rime" then
        only_rime = false
        break
      end
    end

    if not only_rime then
      return original(ctx, items_by_source)
    end

    local items = vim.deepcopy(rime_items)
    table.sort(items, function(a, b)
      local a_sort = a.sortText or a.label or ""
      local b_sort = b.sortText or b.label or ""
      if a_sort ~= b_sort then
        return a_sort < b_sort
      end
      return (a.label or "") < (b.label or "")
    end)

    items = require("blink.cmp.sources.lib").apply_max_items_for_completions(ctx, items)
    return require("blink.cmp.lib.utils").slice(items, 1, list.config.max_items)
  end

  blink_list_patch_applied = true
end

local function ascii_keyword_range(line, col, range)
  local before = line:sub(1, col)
  local start_col, end_col = before:find("[A-Za-z']+$")
  if not start_col or not end_col then
    return col, col
  end

  local start0 = start_col - 1
  local end0 = end_col

  if range == "full" then
    local after = line:sub(col + 1)
    local suffix = after:match("^[A-Za-z']*") or ""
    end0 = end0 + #suffix
  end

  return start0, end0
end

local function show_with_ascii_keyword_range(blink, line)
  local ok_fuzzy, fuzzy = pcall(require, "blink.cmp.fuzzy")
  if not ok_fuzzy then
    pcall(blink.show, {
      force = true,
      trigger_kind = "manual",
    })
    return
  end
  local ok_trigger, trigger = pcall(require, "blink.cmp.completion.trigger")
  if not ok_trigger then
    pcall(blink.show, {
      force = true,
      trigger_kind = "manual",
    })
    return
  end

  local original = fuzzy.get_keyword_range
  fuzzy.get_keyword_range = function(target_line, col, range)
    if target_line == line then
      return ascii_keyword_range(target_line, col, range)
    end
    return original(target_line, col, range)
  end

  pcall(trigger.hide)
  vim.defer_fn(function()
    pcall(trigger.show, {
      force = true,
      trigger_kind = "manual",
      providers = { "blink_rime" },
    })
  end, 1)

  vim.defer_fn(function()
    fuzzy.get_keyword_range = original
  end, 200)
end

local function maybe_retrigger_after_delete()
  local opts = config.get()
  if not is_insert_mode() then
    return
  end

  local bufnr = vim.api.nvim_get_current_buf()
  if not is_buffer_enabled(bufnr) then
    return
  end
  local cursor = vim.api.nvim_win_get_cursor(0)
  local row = cursor[1] - 1
  local col = cursor[2]
  local line = current_line(bufnr, row)
  local previous_line = last_line
  local previous_col = last_col

  last_line = line
  last_col = col

  if type(previous_line) ~= "string" or type(previous_col) ~= "number" then
    return
  end

  local deleted = #line < #previous_line or col < previous_col
  if not deleted then
    if not pending_resume_after_delete then
      return
    end

    local matched_after_resume = token.get_before_cursor(line, col, opts.trigger.keyword_pattern)
    if matched_after_resume and #matched_after_resume.text >= opts.trigger.min_keyword_length then
      pending_resume_after_delete = false
      local ok_blink, blink = pcall(require, "blink.cmp")
      if ok_blink and vim.fn.pumvisible() ~= 1 then
        vim.defer_fn(function()
          if is_insert_mode() then
            show_with_ascii_keyword_range(blink, line)
          end
        end, 10)
      end
    end
    return
  end

  local ok_blink, blink = pcall(require, "blink.cmp")
  if not ok_blink then
    return
  end

  if context.is_blocked(bufnr, row, col, line, opts) then
    pending_resume_after_delete = false
    session.reset(bufnr)
    pcall(blink.hide)
    return
  end

  pending_resume_after_delete = true
  local matched = token.get_before_cursor(line, col, opts.trigger.keyword_pattern)
  if not matched or #matched.text < opts.trigger.min_keyword_length then
    local helper = require("blink-rime.helper.service").new()
    helper:reset(bufnr)
    session.reset(bufnr)
    pcall(blink.hide)
    return
  end

  local helper = require("blink-rime.helper.service").new()
  helper:reset(bufnr)
  if vim.fn.pumvisible() == 1 then
    return
  end

  vim.defer_fn(function()
    if not is_insert_mode() then
      return
    end
    show_with_ascii_keyword_range(blink, line)
  end, 10)
end

local function refresh_completion()
  local opts = config.get()
  if not is_insert_mode() then
    return
  end

  local bufnr = vim.api.nvim_get_current_buf()
  if not is_buffer_enabled(bufnr) then
    local ok_blink, blink = pcall(require, "blink.cmp")
    if ok_blink then
      pcall(blink.hide)
    end
    return
  end
  local cursor = vim.api.nvim_win_get_cursor(0)
  local row = cursor[1] - 1
  local col = cursor[2]
  local line = current_line(bufnr, row)

  local ok_blink, blink = pcall(require, "blink.cmp")
  if not ok_blink then
    return
  end

  if context.is_blocked(bufnr, row, col, line, opts) then
    session.reset(bufnr)
    pcall(blink.hide)
    return
  end

  local matched = token.get_before_cursor(line, col, opts.trigger.keyword_pattern)
  if not matched or #matched.text < opts.trigger.min_keyword_length then
    session.reset(bufnr)
    pcall(blink.hide)
    return
  end

  vim.defer_fn(function()
    if not is_insert_mode() then
      return
    end

    local cursor_now = vim.api.nvim_win_get_cursor(0)
    local row_now = cursor_now[1] - 1
    local col_now = cursor_now[2]
    local line_now = current_line(bufnr, row_now)
    local matched_now = token.get_before_cursor(line_now, col_now, opts.trigger.keyword_pattern)
    if not matched_now or #matched_now.text < opts.trigger.min_keyword_length then
      return
    end

    show_with_ascii_keyword_range(blink, line_now)
  end, 10)
end

function M.setup(opts)
  config.setup(opts)
  require("blink-rime.commands").setup()
  apply_blink_keyword_patch()
  apply_blink_provider_patch()
  apply_blink_list_patch()
  last_line = nil
  last_col = nil
  pending_resume_after_delete = false

  if augroup then
    pcall(vim.api.nvim_del_augroup_by_id, augroup)
  end

  augroup = vim.api.nvim_create_augroup("BlinkRime", { clear = true })
  vim.api.nvim_create_autocmd({ "InsertEnter" }, {
    group = augroup,
    callback = function()
      local cursor = vim.api.nvim_win_get_cursor(0)
      last_col = cursor[2]
      last_line = current_line(vim.api.nvim_get_current_buf(), cursor[1] - 1)
      vim.schedule(refresh_completion)
    end,
  })
  vim.api.nvim_create_autocmd({ "TextChangedI" }, {
    group = augroup,
    callback = function()
      vim.schedule(maybe_retrigger_after_delete)
    end,
  })
end

function M.blink_source()
  return require("blink-rime.blink.source").new()
end

function M.get_source()
  return require("blink-rime.blink.source").new()
end

function M.new()
  return require("blink-rime.blink.source").new()
end

function M.refresh()
  refresh_completion()
end

function M.enable(bufnr)
  bufnr = normalize_bufnr(bufnr)
  buffer_enabled[bufnr] = true
end

function M.disable(bufnr)
  bufnr = normalize_bufnr(bufnr)
  buffer_enabled[bufnr] = false
  require("blink-rime.session").reset(bufnr)
  local ok_blink, blink = pcall(require, "blink.cmp")
  if ok_blink and vim.api.nvim_get_current_buf() == bufnr then
    pcall(blink.hide)
  end
end

function M.is_enabled(bufnr)
  return is_buffer_enabled(bufnr)
end

return M
