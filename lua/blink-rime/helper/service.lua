local Client = require("blink-rime.helper.client")
local config = require("blink-rime.config")
local logger = require("blink-rime.logger")
local protocol = require("blink-rime.helper.protocol")
local session_store = require("blink-rime.session")
local types = require("blink-rime.types")

local M = {}
M.__index = M

local MAX_RECENT_RESULTS = 8

local function cache_key(token_text, page)
  return ("%s:%d"):format(token_text, page or 0)
end

local function clear_session_query_state(session)
  session.request_serial = session.request_serial + 1
  session.active_token = nil
  session.last_query = nil
  session.recent_results = {}
  session.in_flight = {}
end

local function trim_recent_results(session)
  local entries = {}
  for key, value in pairs(session.recent_results) do
    entries[#entries + 1] = {
      key = key,
      stored_at = value.stored_at,
    }
  end
  table.sort(entries, function(a, b)
    return a.stored_at > b.stored_at
  end)

  for index = MAX_RECENT_RESULTS + 1, #entries do
    session.recent_results[entries[index].key] = nil
  end
end

local function to_lookup_result(result, token_text)
  local candidates = {}
  for _, candidate in ipairs(result.candidates or {}) do
    candidates[#candidates + 1] = types.new_candidate({
      candidate_id = candidate.candidateId,
      text = candidate.text,
      comment = candidate.comment,
      consumed_text_length = #token_text,
      request_key = result.requestKey,
    })
  end

  return {
    request_key = result.requestKey,
    composition = result.composition,
    page = result.page,
    page_size = result.pageSize,
    has_prev = result.hasPrev,
    has_next = result.hasNext,
    candidates = candidates,
  }
end

local function repo_root()
  local source = debug.getinfo(1, "S").source:sub(2)
  return vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(source))))
end

function M.new()
  return setmetatable({
    client = Client.new(),
    helper_job = nil,
    helper_starting = false,
  }, M)
end

function M:ensure_started(callback)
  local ok, _ = self.client:connect()
  if ok then
    callback(true)
    return
  end

  if not config.get().helper.auto_start then
    callback(false, "helper auto_start disabled")
    return
  end

  local executable = config.get().helper.executable
    or vim.fs.joinpath(repo_root(), "helper", "target", "debug", "blink-rime-helper")
  if vim.fn.executable(executable) ~= 1 then
    callback(false, ("helper executable not found: %s"):format(executable))
    return
  end

  if self.helper_starting then
    self:_wait_for_helper(callback)
    return
  end
  self.helper_starting = true

  local env = {
    BLINK_RIME_SOCKET_PATH = config.get().helper.socket_path or protocol.default_socket_path(),
  }
  if config.get().helper.schema_id then
    env.BLINK_RIME_SCHEMA = config.get().helper.schema_id
  end
  if config.get().helper.shared_data_dir then
    env.BLINK_RIME_SHARED_DATA_DIR = config.get().helper.shared_data_dir
  end
  if config.get().helper.user_data_dir then
    env.BLINK_RIME_USER_DATA_DIR = config.get().helper.user_data_dir
  end

  self.helper_job = vim.system({ executable }, {
    cwd = repo_root(),
    detach = true,
    text = true,
    env = env,
  }, function(result)
    if result.code ~= 0 then
      logger.warn(("helper exited with code %d: %s"):format(result.code, result.stderr or ""))
    end
    self.helper_job = nil
    self.helper_starting = false
  end)

  self:_wait_for_helper(callback)
end

function M:_wait_for_helper(callback, attempt)
  attempt = attempt or 1
  local connected, error = self.client:connect()
  if connected then
    self.helper_starting = false
    callback(true)
    return
  end

  if attempt >= 10 then
    self.helper_starting = false
    callback(false, error or "helper did not become ready")
    return
  end

  vim.defer_fn(function()
    self:_wait_for_helper(callback, attempt + 1)
  end, 200)
end

function M:lookup(bufnr, token, callback)
  local session = session_store.get(bufnr)
  session.request_serial = session.request_serial + 1
  local request_serial = session.request_serial
  session.active_token = token.text
  local key = cache_key(token.text, 0)

  if session.last_query and session.last_query.input == token.text then
    callback(to_lookup_result(session.last_query, token.text))
    return
  end

  local cached = session.recent_results[key]
  if cached then
    callback(to_lookup_result(cached.result, token.text))
    return
  end

  logger.debug("lookup", bufnr, token.text)

  self:ensure_started(function(ok, error)
    if not ok then
      logger.warn(error or "failed to start helper")
      callback(nil, error)
      return
    end

    if session.in_flight[key] then
      session.in_flight[key][#session.in_flight[key] + 1] = {
        request_serial = request_serial,
        callback = callback,
      }
      return
    end

    session.in_flight[key] = {
      {
        request_serial = request_serial,
        callback = callback,
      },
    }

    self.client:request(protocol.methods.query, {
      sessionId = session.session_id,
      input = token.text,
    }, function(result, request_error)
      local waiters = session.in_flight[key] or {}
      session.in_flight[key] = nil

      if request_error then
        for _, waiter in ipairs(waiters) do
          waiter.callback(nil, request_error)
        end
        return
      end

      local current = session_store.get(bufnr)
      current.last_query = result
      current.recent_results[key] = {
        result = result,
        stored_at = vim.uv.now(),
      }
      trim_recent_results(current)

      local lookup_result = to_lookup_result(result, token.text)
      for _, waiter in ipairs(waiters) do
        local latest = session_store.get(bufnr)
        if latest.request_serial == waiter.request_serial
          and latest.active_token == token.text then
          waiter.callback(lookup_result)
        else
          waiter.callback(nil, "stale")
        end
      end
    end)
  end)
end

function M:status(callback)
  self:ensure_started(function(ok, error)
    if not ok then
      callback(nil, error)
      return
    end

    self.client:request(protocol.methods.get_status, nil, function(result, request_error)
      if request_error then
        callback(nil, request_error)
        return
      end
      callback(result)
    end)
  end)
end

function M:page(bufnr, direction, callback)
  local session = session_store.get(bufnr)
  local last_query = session.last_query
  if not last_query or not last_query.input then
    callback(nil, "no active query")
    return
  end

  session.request_serial = session.request_serial + 1
  local request_serial = session.request_serial
  session.active_token = last_query.input

  self:ensure_started(function(ok, error)
    if not ok then
      callback(nil, error)
      return
    end

    self.client:request(protocol.methods.page, {
      sessionId = session.session_id,
      direction = direction,
    }, function(result, request_error)
      if request_error then
        callback(nil, request_error)
        return
      end

      local current = session_store.get(bufnr)
      current.last_query = result
      current.recent_results[cache_key(result.input, result.page)] = {
        result = result,
        stored_at = vim.uv.now(),
      }
      trim_recent_results(current)

      if current.request_serial ~= request_serial or current.active_token ~= result.input then
        callback(nil, "stale")
        return
      end

      callback(to_lookup_result(result, result.input))
    end)
  end)
end

function M:select(bufnr, candidate, callback)
  local session = session_store.get(bufnr)
  self.client:request(protocol.methods.select, {
    sessionId = session.session_id,
    candidateId = candidate.candidate_id,
  }, function(result, error)
    clear_session_query_state(session)
    if error then
      callback(nil, error)
      return
    end

    callback({
      committed_text = result.committedText,
      consumed_text_length = result.consumedTextLength,
      remaining_composition = result.remainingComposition,
    })
  end)
end

function M:reset(bufnr, callback)
  local session = session_store.get(bufnr)
  clear_session_query_state(session)
  self.client:request(protocol.methods.reset, {
    sessionId = session.session_id,
    reason = "buffer-reset",
  }, function(result, error)
    session_store.reset(bufnr)
    if callback then
      callback(result, error)
    end
  end)
end

return M
