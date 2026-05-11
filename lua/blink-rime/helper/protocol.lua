local M = {}

M.methods = {
  ping = "ping",
  get_status = "getStatus",
  query = "query",
  page = "page",
  select = "select",
  reset = "reset",
}

M.default_socket_path = function()
  local tmpdir = vim.env.TMPDIR
  if tmpdir and tmpdir ~= "" then
    return tmpdir .. "blink-rime-helper.sock"
  end
  return "/tmp/blink-rime-helper.sock"
end

return M
