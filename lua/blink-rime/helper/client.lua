local config = require("blink-rime.config")
local protocol = require("blink-rime.helper.protocol")

local M = {}
M.__index = M

function M.new()
  return setmetatable({
    socket_path = config.get().helper.socket_path or protocol.default_socket_path(),
    channel = nil,
    next_id = 1,
    pending = {},
  }, M)
end

function M:connect()
  if self.channel and self.channel > 0 then
    return true
  end

  local ok, channel = pcall(vim.fn.sockconnect, "pipe", self.socket_path, {
    rpc = false,
    on_data = function(_, data, _)
      self:_on_data(data)
    end,
  })

  if not ok then
    return false, channel
  end

  if channel <= 0 then
    return false, ("failed to connect to %s"):format(self.socket_path)
  end

  self.channel = channel
  return true
end

function M:disconnect()
  if self.channel and self.channel > 0 then
    pcall(vim.fn.chanclose, self.channel)
  end
  self.channel = nil
  for _, pending in pairs(self.pending) do
    pending.callback(nil, "helper disconnected")
  end
  self.pending = {}
end

function M:request(method, params, callback)
  local ok, error = self:connect()
  if not ok then
    callback(nil, error)
    return
  end

  local id = self.next_id
  self.next_id = self.next_id + 1
  self.pending[id] = {
    callback = callback,
  }

  local payload = {
    id = id,
    method = method,
  }
  if params ~= nil then
    payload.params = params
  end

  vim.fn.chansend(self.channel, vim.json.encode(payload) .. "\n")
end

function M:_on_data(data)
  for _, line in ipairs(data or {}) do
    if line ~= "" then
      self:_handle_line(line)
    end
  end
end

function M:_handle_line(line)
  local ok, decoded = pcall(vim.json.decode, line)
  if not ok or type(decoded) ~= "table" then
    return
  end

  local pending = self.pending[decoded.id]
  if not pending then
    return
  end
  self.pending[decoded.id] = nil

  if decoded.error then
    pending.callback(nil, decoded.error.message or "unknown helper error")
    return
  end

  pending.callback(decoded.result, nil)
end

return M
