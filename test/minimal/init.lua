local source = debug.getinfo(1, "S").source:sub(2)
local root = vim.fn.fnamemodify(source, ":p:h:h")
local default_blink_path = vim.fn.stdpath("data") .. "/lazy/blink.cmp"
local blink_path = vim.env.BLINK_CMP_PATH or default_blink_path

vim.opt.runtimepath:prepend(blink_path)
vim.opt.runtimepath:prepend(root)

require("blink-rime").setup({
  debug = true,
  helper = {
    socket_path = vim.env.TMPDIR and (vim.env.TMPDIR .. "blink-rime-helper.sock") or "/tmp/blink-rime-helper.sock",
    executable = vim.env.BLINK_RIME_HELPER_PATH or (root .. "/helper/target/debug/blink-rime-helper"),
  },
})

local ok, blink = pcall(require, "blink.cmp")
if ok then
  blink.setup({
    keymap = {
      preset = "default",
      ["<Tab>"] = {
        function(cmp)
          return cmp.accept({ index = 1 })
        end,
        "fallback",
      },
      ["<C-;>"] = {
        function(cmp)
          return cmp.accept({ index = 2 })
        end,
        "fallback",
      },
      ["<C-'>"] = {
        function(cmp)
          return cmp.accept({ index = 3 })
        end,
        "fallback",
      },
      ["<C-/>"] = {
        function(cmp)
          return cmp.accept({ index = 4 })
        end,
        "fallback",
      },
      ["<C-]>"] = {
        function(cmp)
          return cmp.accept({ index = 5 })
        end,
        "fallback",
      },
      ["<C-.>"] = {
        function()
          vim.cmd("BlinkRimePage next")
          return true
        end,
        "fallback",
      },
      ["<C-,>"] = {
        function()
          vim.cmd("BlinkRimePage prev")
          return true
        end,
        "fallback",
      },
    },
    sources = {
      default = { "blink_rime" },
      providers = {
        blink_rime = {
          name = "blink_rime",
          module = "blink-rime",
        },
      },
    },
  })
end

vim.cmd("set filetype=markdown")
