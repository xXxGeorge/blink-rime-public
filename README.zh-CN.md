# blink-rime

`blink-rime` 是一个基于 `blink.nvim` 的 Neovim 中文输入插件。它不尝试模拟完整输入法前端，而是采用下面这套工作流：

1. 先把拼音直接输入到 buffer
2. 由 `blink-rime` 调用本地 Rime helper 查询候选
3. 通过 `blink.cmp` 菜单选词
4. 选词时只替换已消费的拼音前缀，未消费后缀保留，便于继续补全

当前状态：

- 已对齐 `blink.nvim 1.10.2`
- 当前只支持 macOS
- 适合先在 Markdown 等文本场景试用
- 仓库内直接包含 Rust helper 源码

## 功能特性

- 支持拼音转中文候选
- 支持部分上屏
- 支持翻页
- 支持汉字前缀后的继续补全
- 支持删除后恢复补全
- 支持 Markdown 行内代码和 fenced code block 屏蔽
- 支持 buffer 级启用 / 禁用

## 依赖

使用前需要准备：

- Neovim
- `blink.nvim 1.10.2`
- Rust toolchain
- macOS
- 已安装 Squirrel / Rime

当前实现依赖本机可用的 Rime 共享数据目录。macOS + Squirrel 的常见路径是：

```text
/Library/Input Methods/Squirrel.app/Contents/SharedSupport
```

如果这个目录不存在，helper 无法正常工作。

当前项目里还有一个相关概念：`user_data_dir`。

- `shared_data_dir`
  - 通常来自 Squirrel / Rime 安装本身，偏静态共享资源
- `user_data_dir`
  - 是 helper 运行时使用的 Rime 用户目录，里面会涉及 schema 配置、build 产物、用户词库和学习数据库

当前 `blink-rime` 的默认策略是：

- helper 默认使用独立的 `user_data_dir`
- 默认路径通常是 `~/Library/Application Support/blink-rime-helper/rime-user`
- 启动前会把系统 `~/Library/Rime` 中一部分配置同步到这个独立目录
- 不会直接共用系统输入法正在使用的 `*.userdb` / `LOCK`

这样做的主要目的是避免 helper 和系统输入法争抢 LevelDB 锁。

## 安装方式

### 1. clone 仓库

如果你使用 `lazy.nvim`，一个直接可用的放置方式是把仓库 clone 到你自己习惯管理本地插件的目录，例如：

```sh
git clone <your-repo-url> ~/.config/nvim/local-plugins/blink-rime
```

这里的目录不是固定要求，但后续配置里要引用到这个绝对路径。

### 2. 编译 helper

进入仓库后编译 Rust helper：

```sh
cd ~/.config/nvim/local-plugins/blink-rime/helper
cargo build
```

编译完成后，默认可执行文件路径通常是：

```text
~/.config/nvim/local-plugins/blink-rime/helper/target/debug/blink-rime-helper
```

如果你自己改成 `--release` 构建，就要把下面配置里的 helper 路径一并改成 release 版本。

## lazy.nvim 配置

推荐把配置拆成两部分：

- 一个本地插件声明，负责加载 `blink-rime`
- 一个 `blink.cmp` 配置，负责在 `markdown` 中启用 `blink_rime`

### 1. 注册本地插件

例如新建文件：

```text
~/.config/nvim/lua/plugins/blink-rime.lua
```

内容示例：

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

其中最重要的三项是：

- `dir`
  - 你的本地仓库路径
- `helper.executable`
  - 编译后的 helper 路径
- `helper.shared_data_dir`
  - 你的 Squirrel / Rime 共享数据目录

`helper.user_data_dir` 默认可以不配。当前默认行为已经足够安全，只有在你明确想改 helper 用户目录时才需要手动指定。

### 2. 接入 blink.cmp

在你原本的 `blink.cmp` 配置中，添加 `blink_rime` provider，并让它只在 `markdown` 中启用。

一个推荐的最小接入方式如下：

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

推荐的生产策略是：

- `markdown` 中只启用 `blink_rime`
- 非 `markdown` 文件保持你原本的补全 source

这样风险最小，不会影响其他文件类型。

## 可用命令

插件会提供这些命令：

- `:BlinkRimeEnable`
- `:BlinkRimeDisable`
- `:BlinkRimeEnabled`
- `:BlinkRimeStatus`
- `:BlinkRimePing`
- `:BlinkRimePage prev`
- `:BlinkRimePage next`
- `:BlinkRimeReset`

## 推荐键位

当前仓库内测试和生产草案使用的是：

- `<Tab>` 选第 1 个候选
- `<C-;>` 选第 2 个候选
- `<C-'>` 选第 3 个候选
- `<C-/>` 选第 4 个候选
- `<C-]>` 选第 5 个候选
- `<C-,>` 上一页
- `<C-.>` 下一页

如果这些键位与你现有 `blink.cmp` 或其他插件冲突，最终行为取决于谁先映射、谁吞键。最稳妥的做法是把这些键位统一收口到你自己的 `blink.cmp` keymap 里管理。

## 如何验证是否安装成功

建议按下面顺序验证：

1. 打开一个 Markdown 文件
2. 进入插入模式
3. 输入 `nihao`
4. 预期出现中文候选菜单
5. 用 `<Tab>` 或你自己的 accept 键选词
6. 再测试 `<C-.>` / `<C-,>` 是否能翻页

你也可以用下面命令做诊断：

```vim
:BlinkRimeStatus
```

如果工作正常，通常能看到：

- helper 可执行路径
- helper pid
- socket 路径
- Rime 版本
- shared data dir

## 冷启动说明

完整重启系统后，之前的 helper 进程和 Unix socket 都会消失。第一次打开 Markdown buffer 时，`blink.cmp` 可能会比 helper 完成 Rime 初始化和 socket 监听更早触发补全请求。

在这个很短的窗口期里，Neovim 可能显示找不到 helper 或是：

```text
Vim:connection failed: connection refused
```

如果稍后执行 `:BlinkRimeStatus` 能看到 `state = "ready"`，通常说明配置是正确的，helper 已经可用。这种情况一般不是 helper 二进制丢失，也不是 `socket_path` 写错，而是首次启动时机问题。

可以这样处理：

- 打开第一个 Markdown buffer 后稍等片刻
- 执行一次 `:BlinkRimeStatus`，主动拉起 helper 并检查状态
- 确认 `helper.executable` 指向编译后的 helper 二进制

## 用 `autocmd` 控制启用范围

如果你不想只靠 `blink.cmp` 的 source 组合控制范围，也可以额外用 buffer 级开关：

- `require("blink-rime").enable(bufnr)`
- `require("blink-rime").disable(bufnr)`
- `require("blink-rime").is_enabled(bufnr)`

示例：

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

推荐分工是：

- `autocmd` 负责决定哪些 buffer 开 / 关
- `blink-rime` 内部负责在关闭状态下立即不工作

## 常见问题

### 1. 为什么没有候选弹窗

优先检查：

- `blink-rime` 是否真的被 lazy 加载
- helper 是否已经编译
- `helper.executable` 路径是否正确
- `shared_data_dir` 是否正确
- 当前 buffer 是否真的启用了 `blink_rime`

先执行：

```vim
:BlinkRimeStatus
```

如果这里都不正常，先不要继续查 `blink.cmp`。

### 2. 为什么会出现 documentation 黑框

`documentation` 是 blink.cmp 的候选说明浮窗。当前版本已经避免了 `blink-rime` 因空 comment 打开黑框。

如果你仍看到奇怪的小黑框，优先检查：

- 是否还有别的 source 在 markdown 中同时启用
- 是否是你自己的 snippet / LSP / 其他 completion source 在弹说明

### 3. 是否必须安装 Rime / Squirrel

是。当前 helper 依赖本机已有的 Rime 运行环境和共享数据目录，不是一个纯 Lua 的离线词库实现。

### 4. 仓库必须放在哪个目录

没有硬性要求。只要：

- `dir` 指向你的插件仓库路径
- `helper.executable` 指向你编译出来的 helper

就可以放在任何你愿意管理本地插件的位置。

### 5. 我需要自己设置 `user_data_dir` 吗

通常不需要。

当前默认策略已经会：

- 给 helper 分配独立用户目录
- 启动前同步系统 Rime 的部分配置
- 避免与系统输入法共用 `userdb` 导致锁冲突

只有在你非常明确地想改变 helper 的用户目录位置时，才需要自己配置 `helper.user_data_dir`。

如果你手动把它指向系统 `~/Library/Rime`，就等于显式改成“和系统输入法共用用户目录”的模式，同时也需要自行承担锁冲突风险。

## 已知限制

- 当前只支持 macOS
- 当前主要对齐 `blink.nvim 1.10.2`
- 当前实现含有少量 `blink.cmp` monkey patch
- 当前更推荐先在 Markdown 场景试用
