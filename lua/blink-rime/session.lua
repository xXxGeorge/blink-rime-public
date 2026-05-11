local M = {}

local sessions = {}

local function key(bufnr)
  return tostring(bufnr)
end

function M.get(bufnr)
  local session = sessions[key(bufnr)]
  if session then
    return session
  end

  session = {
    session_id = ("blink-rime:%d"):format(bufnr),
    request_serial = 0,
    active_token = nil,
    last_query = nil,
    recent_results = {},
    in_flight = {},
  }
  sessions[key(bufnr)] = session
  return session
end

function M.reset(bufnr)
  sessions[key(bufnr)] = nil
end

function M.reset_all()
  sessions = {}
end

return M
