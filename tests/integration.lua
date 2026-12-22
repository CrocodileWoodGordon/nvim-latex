local api = vim.api
local function wait_for(predicate, description)
  assert(vim.wait(1800, predicate, 5), description .. "\n" .. api.nvim_exec2("messages", { output = true }).output)
end

local function file_bytes(path)
  local file = assert(io.open(path, "rb"))
  local content = file:read("*a")
  file:close()
  return content
end

local function status()
  return api.nvim_exec2("MarkdownMath status", { output = true }).output
end

local function check(needle, text)
  assert(text:find(needle, 1, true), ("missing %s in %s"):format(needle, text))
end

local function screen()
  vim.cmd("redraw!")
  local rows = {}
  for row = 1, vim.o.lines - 2 do
    local cells = {}
    for col = 1, vim.o.columns do
      cells[col] = vim.fn.screenstring(row, col)
    end
    rows[row] = table.concat(cells):gsub("%s+$", "")
  end
  return table.concat(rows, "\n")
end

local function moved(row)
  api.nvim_win_set_cursor(0, { row, 0 })
  api.nvim_exec_autocmds("CursorMoved", { buffer = 0 })
  vim.wait(60)
end

local function update()
  api.nvim_exec_autocmds("TextChanged", { buffer = 0 })
  vim.wait(130)
end

local function edit(path)
  vim.cmd.edit(vim.fn.fnameescape(path))
  vim.wait(180)
end

vim.o.lines = 44
vim.o.columns = 132
vim.o.hidden = true
vim.o.swapfile = false
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
local original = "tests/fixtures/math.md"
local path = dir .. "/sample.md"
assert(vim.uv.fs_copyfile(original, path))
edit(path)
local buf = api.nvim_get_current_buf()
local rm = require("render-markdown")
local rm_ns = api.nvim_get_namespaces()["render-markdown.nvim"]
local function upstream()
  local result = {}
  for _, m in ipairs(api.nvim_buf_get_extmarks(buf, rm_ns, 0, -1, { details = true })) do
    m[4].ns_id = nil
    result[#result + 1] = vim.inspect({ m[2], m[3], m[4] })
  end
  table.sort(result)
  return table.concat(result, "\n")
end

assert(vim.bo.filetype == "markdown" and vim.wo.conceallevel == 3 and vim.wo.concealcursor == "")
assert(rm.get())
moved(2)
local snapshot = upstream()
for _, hl in ipairs({ "H1", "Code", "Table", "Checked", "Link" }) do
  check(hl, snapshot)
end
if vim.env.MATH_BASELINE then
  assert(vim.fn.exists(":MarkdownMath") == 0)
  assert(vim.fn.writefile(vim.split(snapshot, "\n"), vim.env.MATH_BASELINE) == 0)
  vim.fn.delete(dir, "rf")
  print("original Markdown baseline recorded")
  return
elseif vim.env.MATH_COMPARE then
  assert(snapshot .. "\n" == file_bytes(vim.env.MATH_COMPARE), "upstream extmarks changed")
end

local function decorations(b)
  local result = {}
  for name, id in pairs(api.nvim_get_namespaces()) do
    if name:match("^markdown_math%.") then
      vim.list_extend(result, api.nvim_buf_get_extmarks(b or buf, id, 0, -1, { details = true }))
    end
  end
  return result
end
local function showing() return #decorations() > 0 end
local function hidden() return #decorations() == 0 end

local initial = vim.fn.readfile(original)
local reg, seq = vim.fn.getreg('"'), vim.fn.undotree().seq_cur
assert(vim.fn.exists(":MarkdownMath") == 2)
check("RenderMarkdown toggle", vim.fn.maparg(" tm", "n"))
check("偏好 auto · 实际 unicode 7", status())
assert(api.nvim_exec2("MarkdownMath", { output = true }).output == status())
local completions = vim.fn.getcompletion("MarkdownMath ", "cmdline")
assert(vim.deep_equal(completions, { "auto", "image", "unicode", "status" }), vim.inspect(completions))
local view = screen()
for _, fragment in ipairs({
  "一行两式 x² + y² = z² 与 αᵢ² ≤ β，后面仍有中文。", "圆括号 √(x+1)", "粗体", "链接", "$raw$",
  "E = mc²", "∑ᵢ₌₁ⁿ i = (n(n+1))/2", "∫₀¹ x² dx = 1/3", "│ 变量 │ x₁    │",
  "$5 和 $10", "$abc", "$do_not_render$",
}) do
  check(fragment, view)
end
moved(3)
local source = screen()
check("$x^2 + y^2 = z^2$", source)
check([[$\alpha_i^2 \leq \beta$]], source)
assert(not source:find("αᵢ² ≤ β", 1, true))
check("unicode 5 / source 2", status())
for _, mark in ipairs(decorations()) do
  assert(not mark[4].virt_lines, "unexpected cursor preview")
end
moved(9)
check([[\sum_{i=1}^{n}]], screen())
assert(not screen():find("∑ᵢ₌₁ⁿ", 1, true))
check("unicode 6 / source 1", status())
moved(1)
check("一行两式 x²", screen())
check("∑ᵢ₌₁ⁿ", screen())

local before = status()
check("用法", api.nvim_exec2("MarkdownMath invalid option", { output = true }).output)
assert(status() == before)
local notifications, notify = {}, vim.notify
vim.notify = function(message) notifications[#notifications + 1] = message end
vim.cmd.MarkdownMath("image")
moved(6)
moved(1)
check("偏好 image · 实际 unicode 7", status())
assert(#notifications == 1, vim.inspect(notifications))
assert(not notifications[1]:find("alpha", 1, true))
vim.notify = notify
vim.cmd.MarkdownMath("unicode")
local count = #decorations()
assert(count > 0)
for _, pair in ipairs({ { "disable", "enable" }, { "buf_disable", "buf_enable" },
  { "toggle", "toggle" }, { "buf_toggle", "buf_toggle" }, { "mapping", "mapping" } }) do
  local function toggle(command)
    if command == "mapping" then
      api.nvim_feedkeys(" tm", "mx", false)
    else
      vim.cmd.RenderMarkdown(command)
    end
  end
  toggle(pair[1])
  wait_for(hidden, "decorations on disabled buffer")
  if pair[1]:match("^buf") then assert(rm.get()) end
  check("Markdown 关", status())
  vim.cmd.MarkdownMath("auto")
  vim.cmd.MarkdownMath("unicode")
  assert(hidden())
  toggle(pair[2])
  wait_for(showing, "no decorations on enabled buffer")
  check("偏好 unicode", status())
  assert(#decorations() == count)
end

local modes = {}
api.nvim_create_autocmd("ModeChanged", {
  callback = function()
    local mode = api.nvim_get_mode().mode
    if mode == "i" or mode == "R" or mode == "v" or mode == "V" or mode == "\22" then
      modes[mode] = hidden()
    end
  end,
})
for _, keys in ipairs({ "i", "R", "v", "V", "\22" }) do
  api.nvim_feedkeys(keys .. "\27", "nx", false)
  wait_for(showing, "normal did not restore math")
  assert(modes[keys], "decorations survived mode " .. keys)
end

assert(vim.deep_equal(api.nvim_buf_get_lines(buf, 0, -1, false), initial))
assert(vim.fn.undotree().seq_cur == seq and not vim.bo.modified and vim.fn.getreg('"') == reg)
vim.cmd("silent write")
assert(file_bytes(path) == file_bytes(original), "saved bytes differ")
vim.cmd("normal! 3G0")
assert(vim.fn.search([[\V\alpha]], "c") == 3)
-- Use a native visual selection and yank source bytes.
vim.cmd("normal! 0f$vlly")
assert(vim.fn.getreg('"') == "$x^")
vim.cmd("normal! 0f$laQ")
update()
check("$xQ^2", screen())
moved(2)
check("xQ²", screen())
vim.cmd("silent undo")
update()
assert(vim.deep_equal(api.nvim_buf_get_lines(buf, 0, -1, false), initial))
vim.cmd("silent redo")
update()
moved(2)
check("xQ²", screen())
vim.cmd("silent undo")
update()
moved(1)

vim.cmd("vsplit")
moved(3)
local split = screen()
check("$x^2 + y^2 = z^2$", split)
check("x² + y² = z²", split)
assert(#decorations() > count)
vim.cmd("close")
vim.wait(80)
assert(#decorations() == count)
vim.cmd("setlocal foldmethod=manual")
vim.cmd("8,10fold")
moved(1)
assert(not screen():find("∑", 1, true))
vim.cmd("normal! zR")
moved(1)
check("∑", screen())

local second = dir .. "/other.md"
vim.fn.writefile({ "$x_1$" }, second)
edit(second)
local buf2 = api.nvim_get_current_buf()
assert(hidden())
check("偏好 auto", status())
check("实际 source 1", status())
assert(not screen():find("x₁", 1, true))
check("$x_1$", screen())
vim.cmd.MarkdownMath("unicode")
for i = 1, 30 do
  api.nvim_buf_set_lines(buf2, 0, -1, false, { "$x^" .. (i % 10) .. "$" })
  api.nvim_exec_autocmds("TextChanged", { buffer = buf2 })
end
update()
check("$x^0$", screen())
api.nvim_buf_set_lines(buf2, 1, 1, false, { "" })
moved(2)
check("x⁰", screen())
moved(1)
api.nvim_buf_set_lines(buf2, 0, -1, false, { "", [[异常 $\input{secret}$ 和 $x^2$，$\unknown{x}$]] })
update()
check("unicode 1 / source 2", status())
assert(not status():find("secret", 1, true))
local mixed = screen()
check([[$\input{secret}$]], mixed)
check("x²", mixed)
check([[$\unknown{x}$]], mixed)
vim.cmd("setlocal filetype=tex")
assert(vim.fn.exists(":MarkdownMath") == 0 and #decorations(buf2) == 0)
edit(dir .. "/plain.tex")
assert(vim.fn.exists(":MarkdownMath") == 0)
vim.cmd("enew")
vim.bo.buftype = "nofile"
vim.bo.filetype = "markdown"
vim.wait(100)
assert(vim.fn.exists(":MarkdownMath") == 0)
vim.cmd.buffer(buf)
vim.wait(200)
check("偏好 unicode", status())
check("unicode 7", status())
edit("tests/fixtures/edges.md")
local edges = screen()
check([[\input{not-a-package}]], edges)
check("\\[\n", edges)
check([[$\unknown{x}$ 与 √(x)]], edges)
check("$nested_code$", edges)
local table_width, row_count = nil, 0
for row in edges:gmatch("[^\n]+") do
  if vim.startswith(row, "│") then
    row_count = row_count + 1
    table_width = table_width or vim.fn.strdisplaywidth(row)
    assert(table_width == vim.fn.strdisplaywidth(row), row)
  end
end
assert(row_count == 3)

-- Change the viewport repeatedly and scroll back past fenced code.
local long = { "$x_1$", "", "~~~markdown" }
for _ = 1, 200 do long[#long + 1] = "$ignore$" end
vim.list_extend(long, { "~~~", "", "end $x^2$" })
local scrolling = dir .. "/scroll.md"
vim.fn.writefile(long, scrolling)
edit(scrolling)
for _ = 1, 3 do
  moved(#long)
  vim.cmd("normal! zb")
  api.nvim_exec_autocmds("WinScrolled", {})
  vim.wait(80)
  check("$x^2$", screen())
  moved(#long - 1)
  check("x²", screen())
  check("unicode 1", status())
  moved(1)
  vim.cmd("normal! zt")
  api.nvim_exec_autocmds("WinScrolled", {})
  vim.wait(80)
  check("$x_1$", screen())
  moved(2)
  check("x₁", screen())
  check("unicode 1", status())
end
vim.cmd("silent! %bwipeout!")
vim.fn.delete(dir, "rf")
print("Markdown regression, modes, command, splits, edits and byte preservation passed")
