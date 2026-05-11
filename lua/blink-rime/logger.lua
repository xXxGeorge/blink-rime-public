local M = {}

local function should_log()
  local ok, config = pcall(require, "blink-rime.config")
  return ok and config.get().debug
end

function M.debug(...)
  if not should_log() then
    return
  end
  local parts = vim.tbl_map(tostring, { ... })
  vim.schedule(function()
    vim.notify(table.concat(parts, " "), vim.log.levels.DEBUG, {
      title = "blink-rime",
    })
  end)
end

function M.warn(message)
  vim.schedule(function()
    vim.notify(message, vim.log.levels.WARN, { title = "blink-rime" })
  end)
end

return M
