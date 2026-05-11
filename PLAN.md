# blink-rime 计划

## 目标

做一个名为 `blink-rime` 的 Neovim 插件，基于 `blink.nvim` 的补全框架，实现“英文先输入到 buffer，再通过补全选择中文候选”的输入体验，整体交互尽量接近 `cmp-rime`。

目标交互保持与 `obsidian-engnese-rime` 现有方案一致：

- 用户先直接输入拉丁字母
- 插件将光标前 token 发给本地 Rime helper 查询候选
- 选中候选后，只替换 token 中已经被消费的部分
- 未消费的后缀保留下来，便于继续补全和上屏

## 从 `obsidian-engnese-rime` 复用的思路

下面这些部分可以直接继承：

- 本地 helper 进程维护长生命周期的 Rime session
- 使用 Unix domain socket 做逐行 JSON RPC 通信
- 按编辑器实例隔离 session
- 用请求序号丢弃过期的异步响应
- helper 返回稳定的 candidate ID，并在 `select` 时二次确认
- 依据 `consumed_text_length` 应用候选，而不是整段 token 粗暴替换

下面这些部分需要改成 Neovim 语境下的新实现：

- CodeMirror autocomplete source -> blink.nvim source 适配层
- Obsidian editor/view 生命周期 -> Neovim buffer/window/autocmd 生命周期
- Obsidian 上下文屏蔽 -> Treesitter 或 syntax 规则驱动的 markdown/code/math 屏蔽
- helper 进程的启动、归属、重连和重启策略

## 当前骨架结构

当前仓库已经先搭了这一层结构：

- `lua/blink-rime/source.lua`
  - 不依赖具体编辑器适配细节的补全流程
  - token 提取
  - helper 查询
  - 候选执行
- `lua/blink-rime/blink/source.lua`
  - 面向 blink.nvim 的适配层
- `lua/blink-rime/helper/client.lua`
  - socket 通信层
- `lua/blink-rime/helper/service.lua`
  - 带 session 感知的 helper 调用、缓存和重连策略
- `lua/blink-rime/text_edit.lua`
  - 按 helper 返回的 `consumed_text_length` 应用文本替换
- `lua/blink-rime/session.lua`
  - 按 buffer 管理状态

## 约束

- 第一版不尝试模拟完整 IME preedit UI
- 英文输入仍然直接写入 buffer
- 候选应用后必须保留未消费的后缀
- 核心状态管理不要直接绑死在 blink 的 API 上
- helper 协议尽量贴近现有 Obsidian helper，方便复用 Rust 端实现

## 待办

### 阶段 1：确定 blink 集成边界

- [x] 确认目标 `blink.nvim` 版本对应的 source/provider API
- [x] 按该 API 调整 `lua/blink-rime/source.lua` 的返回结构
- [x] 确认 `resolve` / `execute` 钩子应该如何改写 buffer
- [x] 增加一个最小可手测的本地加载方式，方便迭代

### 阶段 2：实现 Neovim 侧核心逻辑

- [x] 把当前 stub token 读取替换成真正基于光标位置的 buffer 读取
- [x] 增加上下文屏蔽规则
- [x] 用 autocmd 接管每个 buffer 的 session 生命周期
- [x] 实现请求序号和过期响应丢弃逻辑
- [x] 增加每个 buffer 的最近查询缓存

### 阶段 3：接入 helper

- [x] 将已迁入仓库的 Rust helper 改名并完成 Neovim 接线
- [x] 将协议、环境变量、默认 socket 路径从 `engnese` 命名改为 `blink-rime`
- [x] 用 `vim.uv` 或 `vim.fn.sockconnect` 实现 Neovim Lua client
- [x] 支持 `ping`、`query`、`page`、`select`、`reset`、`getStatus`
  - [x] `ping`
  - [x] `query`
  - [x] `page`
  - [x] `select`
  - [x] `reset`
  - [x] `getStatus`
- [x] 设计 helper 自动启动和诊断命令

### 阶段 4：补全应用与交互

- [x] 将 helper 返回结果映射为 blink completion item
- [x] 按 `consumed_text_length` 应用提交结果
- [x] 保留未消费后缀，支持部分上屏
- [x] 在候选 detail / documentation 中展示 comment
- [x] 修复汉字前缀 + 拉丁 token 的补全边界
- [x] 修复删除后紧挨汉字时无法恢复弹窗的问题
- [x] 打通 helper 翻页链路，并能刷新当前 blink 菜单
- [x] 提供最小可用的翻页和快捷键选词方案

### 当前状态

- [x] 纯拉丁 token 可以稳定出第一页候选
- [x] 选中候选后可以正确上屏
- [x] 汉字前缀 + 拉丁 token 的补全边界问题已修复到可用状态
- [x] 删除汉字或字母后、重新紧挨汉字输入时的恢复链路已修复到可用状态
- [x] 当前人工手测用例已全部通过
- [x] buffer 级 `enable` / `disable` 与用户命令已可用
- [x] 翻页快捷键已可用：`<C-,>` / `<C-.>`
- [x] `blink-rime` 场景下已避免空 documentation 黑框
- [ ] “部分上屏后剩余后缀立即继续弹窗” 仍建议继续观察和收口
- [ ] 还缺少自动化测试与正式文档收口

### 阶段 5：打包与质量保证

- [ ] 编写安装与配置文档
- [ ] 优先补齐 macOS 下的 helper 构建说明
- [ ] 为 helper 协议增加 smoke test
- [ ] 为 token 提取和文本替换增加 Lua 测试
- [ ] 在 markdown、代码块、普通文本中验证行为
- [ ] 整理一份可重复执行的人工回归用例清单

## 下一步开发计划

### 近期重点

- [x] 明确生产接入策略采用方案 A：按 filetype 固定 source 组合，不在同一 buffer 中动态切 source 模式
- [x] 把当前最小环境键位和推荐配置写入文档
- [x] 补充中英双语 README 与 production guidance
- [ ] 增加删除、部分上屏、汉字邻接、翻页四类最小回归测试
- [ ] 为 helper 协议增加 smoke test，覆盖 `query/page/select/reset/getStatus`
- [ ] 评估是否需要把当前 blink monkey patch 收敛为可配置开关
- [ ] 在真实生产配置中验证非 markdown 场景下的 LSP/documentation 链路

### 生产接入策略

- [x] 生产环境先采用方案 A
- [x] `markdown` 中只启用 `blink_rime`
- [x] 非 `markdown` 文件保持原有 `blink.cmp` source 组合
- [x] 已提供生产环境配置草案：`production_plugins_completion.lua` / `production_plugins_blink-rime.lua`
- [ ] 如后续确有需要，再评估方案 B：同一 buffer 内动态切换 source 模式

### 建议优先验证的手测场景

- [x] `nihao` -> 选成 `你好` -> 继续输入 `xiansheng`
- [x] `你好先生` -> 回退成 `你好` -> 输入 `xiansheng`
- [x] `你好hao` -> 删除一个字母 -> 继续输入剩余拼音
- [x] `nihaoxiongdi` -> 先把 `nihao` 选成 `你好` -> 继续处理 suffix
- [x] `那abeierdingli` -> 连续输入到长 token，确认中途不丢弹窗
- [x] `你好,` -> 删除标点 -> 再输入拼音
- [x] `nihao` -> 翻到第二页 -> 直接选词
- [x] `nihao` -> 翻页后继续输入或回退，确认页状态不会残留
- [x] Markdown 行内代码里输入拼音，不应触发
- [x] fenced code block 里输入拼音，不应触发

## 待决策问题

- [x] `blink-rime` 是否应该在仓库内直接携带 Rust helper
- [x] 上下文屏蔽规则第一版是先用 markdown 启发式，还是直接上 Treesitter
- [x] 翻页和快捷键选词是否进入 v1，还是等基础 source-select 流程稳定后再做
- [x] 是只支持一个明确的 `blink.nvim` API 版本，还是做一层薄兼容
