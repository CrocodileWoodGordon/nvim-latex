-- Run from the project root with an already installed render-markdown.nvim.
local root = vim.fn.getcwd()
local dir = vim.env.RENDER_MARKDOWN_DIR or (vim.fn.stdpath("config") .. "/.plugins/render-markdown.nvim")
assert(vim.uv.fs_stat(dir .. "/lua/render-markdown/init.lua"), "请设置 RENDER_MARKDOWN_DIR")
vim.g.mapleader = " "
vim.opt.rtp:prepend(dir)
vim.opt.rtp:prepend(root)
vim.env.NVIM_MARKDOWN_MATH_DIR = root

local spec = dofile("examples/render-markdown.lua")[1]
if vim.env.MATH_BASELINE then
  require("render-markdown").setup(spec.opts)
else
  spec.config(nil, spec.opts)
end
vim.api.nvim_create_autocmd("FileType", {
  pattern = "markdown",
  callback = function(ev) pcall(vim.treesitter.start, ev.buf, "markdown") end,
})
vim.cmd("filetype on")
vim.cmd("runtime plugin/render-markdown.lua")
