-- 放入 NvChad 的 lua/plugins/render-markdown.lua，或仅合并新增部分。
local dir = vim.env.NVIM_MARKDOWN_MATH_DIR or (vim.fn.stdpath("config") .. "/local/nvim-latex")
local present = vim.uv.fs_stat(dir .. "/lua/markdown_math/init.lua")

return {
  {
    "MeanderingProgrammer/render-markdown.nvim",
    ft = { "markdown" },
    dependencies = present and { { dir = dir, name = "nvim-latex" } } or {},
    opts = {
      heading = {
        sign = false,
        icons = { "", "", "", "", "", "" },
        width = { "full", "full", "full", "block", "block", "block" },
      },
      code = {
        sign = false,
        width = "block",
        right_pad = 1,
      },
      dash = { icon = "─" },
      bullet = { icons = { "●", "○", "◆", "◇" } },
      checkbox = {
        unchecked = { icon = "󰄱 " },
        checked = { icon = "󰱒 " },
      },
      pipe_table = { preset = "round" },
    },
    config = function(_, opts)
      if present then
        local ok, merged = pcall(function()
          return require("markdown_math").integrate(opts)
        end)
        if ok then
          opts = merged
        else
          vim.notify("MarkdownMath 加载失败，沿用原 Markdown 配置", vim.log.levels.WARN)
        end
      end
      require("render-markdown").setup(opts)
      vim.keymap.set("n", "<leader>tm", "<cmd>RenderMarkdown toggle<CR>", { desc = "Toggle Markdown Render" })
    end,
  },
}
