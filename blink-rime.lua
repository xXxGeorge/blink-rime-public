return {
  {
    dir = vim.fn.expand("~/local-plugins/blink-rime"),
    name = "blink-rime",
    ft = { "markdown" },
    config = function()
      require("blink-rime").setup({
        enabled = true,
        helper = {
          executable = vim.fn.expand("~/local-plugins/blink-rime/helper/target/debug/blink-rime-helper"),
          socket_path = vim.env.TMPDIR and (vim.env.TMPDIR .. "blink-rime-helper.sock") or "/tmp/blink-rime-helper.sock",
          shared_data_dir = "/Library/Input Methods/Squirrel.app/Contents/SharedSupport",
        },
        context = {
          markdown_inline_code = true,
          markdown_fenced_code_block = true,
        },
      })
    end,
  },
}
