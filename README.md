# blink-rime

Chinese documentation: [README.zh-CN.md](./README.zh-CN.md)

`blink-rime` is a Chinese input plugin for Neovim built on top of `blink.nvim`. It does not try to implement a full IME frontend. Instead, it uses this workflow:

1. Type pinyin directly into the buffer
2. `blink-rime` asks a local Rime helper for candidates
3. Pick candidates from the `blink.cmp` menu
4. Selection replaces only the consumed pinyin prefix, while the remaining suffix stays in the buffer for continued completion

Current status:

- aligned to `blink.nvim 1.10.2`
- macOS only
- best suited for Markdown and text-oriented workflows first
- Rust helper source is included in this repository

## Features

- Pinyin-to-Chinese candidates
- Partial commit
- Paging
- Continued completion after Hanzi prefixes
- Recovery after deletion
- Blocking inside Markdown inline code and fenced code blocks
- Buffer-local enable / disable

## Requirements

Before using the plugin, make sure you have:

- Neovim
- `blink.nvim 1.10.2`
- Rust toolchain
- macOS
- Squirrel / Rime installed

The current implementation depends on a valid local Rime shared data directory. A common macOS + Squirrel path is:

```text
/Library/Input Methods/Squirrel.app/Contents/SharedSupport
```

If this directory does not exist, the helper will not work.

There is another related concept in this project: `user_data_dir`.

- `shared_data_dir`
  - usually comes from the Squirrel / Rime installation itself and holds shared static resources
- `user_data_dir`
  - is the Rime user directory used by the helper at runtime, including schema config, build artifacts, user dictionaries, and learning databases

The current default strategy in `blink-rime` is:

- the helper uses an isolated `user_data_dir` by default
- the default path is typically `~/Library/Application Support/blink-rime-helper/rime-user`
- before startup, selected config files from the system `~/Library/Rime` are synced into that isolated directory
- it does not directly share the system input method's active `*.userdb` / `LOCK` files

The main reason for this design is to avoid LevelDB lock conflicts between the helper and the system input method.

## Installation

### 1. Clone the repository

If you use `lazy.nvim`, a straightforward option is to clone this repo into a directory where you keep local plugins, for example:

```sh
git clone <your-repo-url> ~/.config/nvim/local-plugins/blink-rime
```

That location is not mandatory, but the path must match your later plugin config.

### 2. Build the helper

Build the Rust helper:

```sh
cd ~/.config/nvim/local-plugins/blink-rime/helper
cargo build
```

The default binary path will usually be:

```text
~/.config/nvim/local-plugins/blink-rime/helper/target/debug/blink-rime-helper
```

If you build with `--release`, update your config accordingly.

## lazy.nvim Setup

The recommended setup is split into two parts:

- one local plugin declaration that loads `blink-rime`
- one `blink.cmp` config that enables `blink_rime` only in `markdown`

### 1. Register the local plugin

For example, create:

```text
~/.config/nvim/lua/plugins/blink-rime.lua
```

Example content:

```lua
return {
  {
    dir = vim.fn.expand("~/.config/nvim/local-plugins/blink-rime"),
    name = "blink-rime",
    ft = { "markdown" },
    config = function()
      require("blink-rime").setup({
        enabled = true,
        helper = {
          executable = vim.fn.expand("~/.config/nvim/local-plugins/blink-rime/helper/target/debug/blink-rime-helper"),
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
```

The three most important fields are:

- `dir`
  - path to your local repository checkout
- `helper.executable`
  - path to the compiled helper binary
- `helper.shared_data_dir`
  - path to your Squirrel / Rime shared data directory

`helper.user_data_dir` is usually optional. The default behavior is already the safer mode, and you only need to set it explicitly if you intentionally want a different helper user directory.

### 2. Integrate with blink.cmp

In your existing `blink.cmp` setup, add a `blink_rime` provider and enable it only in `markdown`.

A recommended minimal integration looks like this:

```lua
return {
  {
    "saghen/blink.cmp",
    version = "1.*",
    opts = {
      keymap = {
        preset = "none",
        ["<C-j>"] = { function(cmp) return cmp.select_next({ auto_insert = false }) end, "fallback" },
        ["<C-k>"] = { function(cmp) return cmp.select_prev({ auto_insert = false }) end, "fallback" },
        ["<Tab>"] = {
          function(cmp) return cmp.accept() end,
          "fallback",
        },
        ["<C-;>"] = { function(cmp) return cmp.accept({ index = 2 }) end, "fallback" },
        ["<C-'>"] = { function(cmp) return cmp.accept({ index = 3 }) end, "fallback" },
        ["<C-/>"] = { function(cmp) return cmp.accept({ index = 4 }) end, "fallback" },
        ["<C-]>"] = { function(cmp) return cmp.accept({ index = 5 }) end, "fallback" },
        ["<C-,>"] = {
          function()
            vim.cmd("BlinkRimePage prev")
            return true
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
      },
      sources = {
        default = function()
          if vim.bo.filetype == "markdown" then
            return { "blink_rime" }
          end
          return { "lsp", "path", "snippets", "buffer" }
        end,
        providers = {
          blink_rime = {
            name = "blink_rime",
            module = "blink-rime",
            score_offset = 100,
          },
        },
      },
      completion = {
        documentation = {
          auto_show = true,
        },
      },
    },
  },
}
```

Recommended production strategy:

- only enable `blink_rime` in `markdown`
- keep your existing completion sources everywhere else

This keeps risk low and avoids affecting other filetypes.

## Commands

The plugin provides:

- `:BlinkRimeEnable`
- `:BlinkRimeDisable`
- `:BlinkRimeEnabled`
- `:BlinkRimeStatus`
- `:BlinkRimePing`
- `:BlinkRimePage prev`
- `:BlinkRimePage next`
- `:BlinkRimeReset`

## Recommended Keybindings

The current repo test/production drafts use:

- `<Tab>` accept item 1
- `<C-;>` accept item 2
- `<C-'>` accept item 3
- `<C-/>` accept item 4
- `<C-]>` accept item 5
- `<C-,>` previous page
- `<C-.>` next page

If these keys conflict with your existing `blink.cmp` or other plugin mappings, the final behavior depends on which mapping wins. The safest approach is to centralize these bindings in your own `blink.cmp` config.

## How to Verify Installation

Recommended verification flow:

1. Open a Markdown file
2. Enter insert mode
3. Type `nihao`
4. Expect a Chinese completion menu
5. Use `<Tab>` or your own accept key to select a candidate
6. Test `<C-.>` / `<C-,>` for paging

You can also inspect helper status with:

```vim
:BlinkRimeStatus
```

When things are working, it should typically show:

- helper executable path
- helper pid
- socket path
- Rime version
- shared data dir

## Cold Start Note

After a full system reboot, the helper process and its Unix socket no longer exist. The first Markdown buffer may trigger `blink.cmp` before the helper has finished starting Rime and binding the socket.

In that short window, Neovim may show:

```text
Vim:connection failed: connection refused
```

If `:BlinkRimeStatus` later reports `state = "ready"`, the configuration is usually correct and the helper is already usable. This is a startup timing issue, not a missing helper binary or a wrong `socket_path`.

Practical checks:

- wait briefly after opening the first Markdown buffer
- run `:BlinkRimeStatus` once to force helper startup and inspect status
- verify that `helper.executable` points to the compiled helper binary

## Using `autocmd` to Control Scope

If you do not want to rely only on `blink.cmp` source composition, you can also use the buffer-local switches:

- `require("blink-rime").enable(bufnr)`
- `require("blink-rime").disable(bufnr)`
- `require("blink-rime").is_enabled(bufnr)`

Example:

```lua
local blink_rime = require("blink-rime")

vim.api.nvim_create_autocmd("FileType", {
  pattern = { "markdown", "quarto", "text" },
  callback = function(args)
    blink_rime.enable(args.buf)
  end,
})

vim.api.nvim_create_autocmd("FileType", {
  pattern = { "lua", "rust", "python", "javascript", "typescript" },
  callback = function(args)
    blink_rime.disable(args.buf)
  end,
})
```

Recommended responsibility split:

- `autocmd` decides which buffers should be enabled or disabled
- `blink-rime` itself immediately stops working in disabled buffers

## FAQ

### 1. Why is there no completion popup

Check these first:

- whether `blink-rime` was actually loaded by lazy
- whether the helper was built
- whether `helper.executable` is correct
- whether `shared_data_dir` is correct
- whether the current buffer really enables `blink_rime`

Start with:

```vim
:BlinkRimeStatus
```

If this is already broken, do not debug `blink.cmp` first.

### 2. Why do I still see a black documentation popup

`documentation` is blink.cmp's extra info popup. The current version already avoids opening it for empty `blink-rime` comments.

If you still see a strange black popup, first check:

- whether other sources are still enabled in Markdown
- whether the popup is actually coming from snippets, LSP, or another completion source

### 3. Do I really need Rime / Squirrel installed

Yes. The helper depends on an existing local Rime environment and shared data directory. This is not a pure Lua standalone dictionary implementation.

### 4. Does the repository have to live in a specific directory

No. It can live anywhere, as long as:

- `dir` points to the repository checkout
- `helper.executable` points to your compiled helper binary

### 5. Do I need to configure `user_data_dir` myself

Usually no.

The current default strategy already:

- gives the helper its own isolated user directory
- syncs selected system Rime config before startup
- avoids sharing the active `userdb` with the system input method

You only need to set `helper.user_data_dir` if you deliberately want to change where the helper stores its user-side data.

If you point it to the system `~/Library/Rime`, you are explicitly switching into a shared-user-directory mode, and you must accept the risk of lock conflicts yourself.

## Known Limitations

- macOS only
- primarily aligned to `blink.nvim 1.10.2`
- includes a small amount of `blink.cmp` monkey patching
- currently best introduced in Markdown first
