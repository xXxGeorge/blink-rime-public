local source = debug.getinfo(1, "S").source:sub(2)
local root = vim.fn.fnamemodify(source, ":p:h:h")

vim.opt.runtimepath:prepend(root)

local specs = {
  "test.lua.token_spec",
  "test.lua.text_edit_spec",
}

for _, spec in ipairs(specs) do
  require(spec).run()
end

print("blink-rime lua specs: ok")
vim.cmd("qa")
