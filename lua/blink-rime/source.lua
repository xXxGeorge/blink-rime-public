local config = require("blink-rime.config")
local context = require("blink-rime.context")
local helper_service = require("blink-rime.helper.service")
local logger = require("blink-rime.logger")
local token = require("blink-rime.token")
local types = require("blink-rime.types")

local M = {}
M.__index = M

local function retrigger_completion_after_accept()
  vim.schedule(function()
    vim.defer_fn(function()
      pcall(require("blink-rime").refresh)
    end, 10)
  end)
end

local function comment_to_metadata(comment, opts)
  if not opts.completion.show_comment then
    return nil, nil
  end

  if type(comment) ~= "string" then
    return nil, nil
  end

  if vim.trim(comment) == "" then
    return nil, nil
  end

  return comment, comment
end

function M.new()
  return setmetatable({
    helper = helper_service.new(),
  }, M)
end

function M:enabled()
  return require("blink-rime").is_enabled(vim.api.nvim_get_current_buf())
end

function M:get_trigger_characters()
  return {}
end

function M:get_completions(ctx, callback)
  local opts = config.get()
  local bufnr = ctx.bufnr or vim.api.nvim_get_current_buf()
  local row = ctx.cursor[1] - 1
  local col = ctx.cursor[2]
  local line = ctx.line

  if not require("blink-rime").is_enabled(bufnr) then
    callback({ items = {} })
    return
  end

  if context.is_blocked(bufnr, row, col, line, opts) then
    callback({ items = {} })
    return
  end

  local matched = token.get_before_cursor(line, col, opts.trigger.keyword_pattern)
  if not matched or #matched.text < opts.trigger.min_keyword_length then
    callback({ items = {} })
    return
  end

  self.helper:lookup(bufnr, matched, function(result, error)
    if error or not result then
      callback({ items = {} })
      return
    end

    local items = {}
    for index, candidate in ipairs(result.candidates or {}) do
      local detail, documentation = comment_to_metadata(candidate.comment, opts)
      items[#items + 1] = {
        label = candidate.text,
        kind = require("blink.cmp.types").CompletionItemKind.Text,
        detail = detail,
        filterText = matched.text,
        sortText = ("%04d"):format(index),
        insertText = candidate.text,
        textEdit = {
          newText = candidate.text,
          range = types.range(row, matched.start_col, matched.end_col),
        },
        documentation = documentation,
        data = {
          blink_rime = {
            token = matched,
            candidate = candidate,
          },
        },
      }
    end

    callback({
      items = items,
      is_incomplete_forward = true,
      is_incomplete_backward = true,
    })
  end)
end

function M:resolve(item, callback)
  callback(item)
end

function M:execute(ctx, item, callback, _default_implementation)
  local payload = item.data and item.data.blink_rime
  if not payload then
    callback()
    return
  end

  local bufnr = ctx.bufnr or vim.api.nvim_get_current_buf()
  local row = ctx.cursor[1] - 1

  self.helper:select(bufnr, payload.candidate, function(selection, error)
    if error or not selection then
      callback()
      return
    end

    local text_edit = require("blink-rime.text_edit")
    local suffix = payload.token.text:sub((selection.consumed_text_length or 0) + 1)
    text_edit.apply_candidate(bufnr, row, payload.token, {
      text = selection.committed_text,
      consumed_text_length = selection.consumed_text_length,
      remaining_composition = selection.remaining_composition,
    })

    callback()

    if suffix ~= "" or (selection.remaining_composition or "") ~= "" then
      retrigger_completion_after_accept()
    end
  end)
end

return M
