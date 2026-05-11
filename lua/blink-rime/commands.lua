local M = {}

function M.setup()
  vim.api.nvim_create_user_command("BlinkRimeEnable", function(opts)
    local bufnr = opts.args ~= "" and tonumber(opts.args) or vim.api.nvim_get_current_buf()
    require("blink-rime").enable(bufnr)
    vim.notify(("blink-rime enabled for buffer %d"):format(bufnr), vim.log.levels.INFO, { title = "blink-rime" })
  end, {
    nargs = "?",
  })

  vim.api.nvim_create_user_command("BlinkRimeDisable", function(opts)
    local bufnr = opts.args ~= "" and tonumber(opts.args) or vim.api.nvim_get_current_buf()
    require("blink-rime").disable(bufnr)
    vim.notify(("blink-rime disabled for buffer %d"):format(bufnr), vim.log.levels.INFO, { title = "blink-rime" })
  end, {
    nargs = "?",
  })

  vim.api.nvim_create_user_command("BlinkRimeEnabled", function(opts)
    local bufnr = opts.args ~= "" and tonumber(opts.args) or vim.api.nvim_get_current_buf()
    local enabled = require("blink-rime").is_enabled(bufnr)
    vim.notify(
      ("buffer %d blink-rime enabled = %s"):format(bufnr, tostring(enabled)),
      vim.log.levels.INFO,
      { title = "blink-rime" }
    )
  end, {
    nargs = "?",
  })

  vim.api.nvim_create_user_command("BlinkRimeStatus", function()
    require("blink-rime.helper.service").new():status(function(result, error)
      if error then
        vim.notify(error, vim.log.levels.ERROR, { title = "blink-rime" })
        return
      end
      vim.notify(vim.inspect(result), vim.log.levels.INFO, { title = "blink-rime" })
    end)
  end, {})

  vim.api.nvim_create_user_command("BlinkRimeReset", function()
    require("blink-rime.session").reset(vim.api.nvim_get_current_buf())
  end, {})

  vim.api.nvim_create_user_command("BlinkRimePing", function()
    local client = require("blink-rime.helper.client").new()
    client:request("ping", nil, function(result, error)
      if error then
        vim.notify(error, vim.log.levels.ERROR, { title = "blink-rime" })
        return
      end
      vim.notify(vim.inspect(result), vim.log.levels.INFO, { title = "blink-rime" })
    end)
  end, {})

  vim.api.nvim_create_user_command("BlinkRimeDebugQuery", function(opts)
    local input = opts.args ~= "" and opts.args or "nihao"
    local source = require("blink-rime").new()
    source:get_completions({
      bufnr = vim.api.nvim_get_current_buf(),
      cursor = { vim.api.nvim_win_get_cursor(0)[1], #input },
      line = input,
    }, function(result)
      vim.notify(vim.inspect(result), vim.log.levels.INFO, { title = "blink-rime" })
    end)
  end, {
    nargs = "?",
  })

  vim.api.nvim_create_user_command("BlinkRimeDebugContext", function()
    local source = require("blink-rime").new()
    local cursor = vim.api.nvim_win_get_cursor(0)
    local row = cursor[1] - 1
    local line = vim.api.nvim_buf_get_lines(0, row, row + 1, false)[1] or ""
    source:get_completions({
      bufnr = vim.api.nvim_get_current_buf(),
      cursor = cursor,
      line = line,
      bounds = nil,
      keyword = nil,
    }, function(result)
      vim.notify(vim.inspect({
        line = line,
        cursor = cursor,
        result = result,
      }), vim.log.levels.INFO, { title = "blink-rime" })
    end)
  end, {})

  vim.api.nvim_create_user_command("BlinkRimePage", function(opts)
    local direction = opts.args == "prev" and "prev" or "next"
    local bufnr = vim.api.nvim_get_current_buf()
    require("blink-rime.helper.service").new():page(bufnr, direction, function(result, error)
      if error then
        vim.notify(error, vim.log.levels.WARN, { title = "blink-rime" })
        return
      end

      vim.schedule(function()
        pcall(require("blink-rime").refresh)
      end)
    end)
  end, {
    nargs = 1,
    complete = function()
      return { "prev", "next" }
    end,
  })
end

return M
