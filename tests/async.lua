local api = vim.api
vim.env.TERM, vim.env.TMUX, vim.env.TERM_PROGRAM = "xterm-kitty", nil, nil
vim.o.termguicolors = true
vim.o.hidden = true
vim.o.swapfile = false
vim.o.lines, vim.o.columns = 44, 160
local messages, frames, tasks, checks = {}, {}, {}, 0
local missing = false
vim.notify = function(msg) messages[#messages + 1] = msg end
api.nvim_list_uis = function() return { { chan = 99, stdout_tty = true } } end
api.nvim_ui_send = function(data)
  assert(not data:find("formula", 1, true) and not data:find("t=f", 1, true))
  frames[#frames + 1] = { cmd = data:match("a=(%a)"), data = data, id = tonumber(data:match("i=(%d+)")) }
end
local png = require("markdown_math.png")
png.check = function()
  checks = checks + 1
  if missing then return false, "缺少图片依赖 pdflatex" end
  return true
end
png.start = function(tex, block, fg, _, done)
  local task = { tex = tex, block = block, fg = fg, done = done }
  tasks[#tasks + 1] = task
  return function() task.cancelled = true end
end
local function response(id, data)
  api.nvim_exec_autocmds("TermResponse", { data = { chan = 99, sequence = "\27_Gi=" .. id .. data } })
end
local function status()
  return api.nvim_exec2("MarkdownMath", { output = true }).output
end
local function expect(s)
  assert(status():find(s, 1, true), s .. " absent in " .. status())
end
local function wait(cond)
  assert(vim.wait(1700, cond, 5), "timed out / " .. status())
end
local function support()
  local query = frames[#frames]
  assert(query and query.cmd == "q" and query.data:find(";AAAA", 1, true))
  response(query.id, ";OK")
  assert(frames[#frames].cmd == "q" and frames[#frames].id ~= query.id)
  response(frames[#frames].id, ",e=T,U=1;OK")
  vim.wait(25)
end
local function ack()
  for _, frame in ipairs(frames) do
    if frame.cmd == "T" and not frame.seen then
      frame.seen = true
      response(frame.id, ";OK")
    end
  end
  vim.wait(25)
end
local function success(index)
  tasks[index].done({ bytes = "PNG", width = 65, height = 23 })
  vim.wait(25)
end
local function toggle(pref)
  vim.cmd.MarkdownMath(pref)
end
local function open(lines)
  vim.cmd("enew")
  api.nvim_buf_set_lines(0, 0, -1, false, lines)
  vim.bo.filetype = "markdown"
  vim.wait(160)
end

open({ "", "$a$ and $b$ and $a$ and $c$", "", "$$d$$" })
local first = api.nvim_get_current_buf()
expect("unicode 5")
assert(#frames == 1 and #tasks == 0 and checks == 1)
toggle("unicode")
response(frames[1].id, ";OK")
vim.wait(30)
assert(#frames == 1 and #tasks == 0)
toggle("image")
support()
assert(#tasks == 2 and tasks[1].tex == "a" and tasks[2].tex == "b")
toggle("unicode")
assert(tasks[1].cancelled and tasks[2].cancelled)
success(1)
success(2)
expect("偏好 unicode · 实际 unicode 5")
assert(#frames == 3)
toggle("image")
support()
assert(#tasks == 4)
success(3)
assert(#tasks == 5 and tasks[5].tex == "c")
expect("unicode 5")
ack()
expect("image 2 / unicode 3")
tasks[4].done(nil, "排版失败")
wait(function() return #tasks == 6 end)
assert(tasks[6].block and tasks[6].tex == "d")
success(5)
success(6)
ack()
expect("image 4 / unicode 1")
expect("排版失败")
assert(#messages == 1)
local writes = #frames
for _ = 1, 10 do
  api.nvim_exec_autocmds("CursorMoved", { buffer = first })
  vim.wait(5)
end
assert(#tasks == 6 and #frames == writes and #messages == 1)
toggle("auto")
support()
assert(#tasks == 7 and tasks[7].tex == "b")
success(7)
ack()
expect("偏好 auto · 实际 image 5")
local count = #frames
status()
assert(#frames == count and checks == 4)
vim.cmd("vsplit")
vim.wait(140)
ack()
expect("image 5")
vim.cmd("close")
vim.wait(130)
expect("image 5")
assert(#tasks == 7 and #frames == count)

-- In-flight placement is retired on disconnect. Old IDs are never accepted.
api.nvim_exec_autocmds("UILeave", {})
vim.wait(25)
support()
local old = frames[#frames].id
assert(frames[#frames].cmd == "T")
toggle("unicode")
assert(frames[#frames].cmd == "d")
response(old, ";OK")
expect("偏好 unicode · 实际 unicode 5")
missing = true
toggle("image")
expect("偏好 image · 实际 unicode 5")
expect("缺少图片依赖")
missing = false
toggle("image")
support()
ack()
expect("image 5")
assert(#tasks == 7 and #messages == 2)

-- The cursor owns a source-only row, even in a one-line file.
open({ "$e$" })
local second = api.nvim_get_current_buf()
expect("偏好 auto · 实际 source 1")
assert(#tasks == 7)
api.nvim_buf_set_lines(second, 0, -1, false, { "", "$e$" })
api.nvim_exec_autocmds("TextChanged", { buffer = second })
wait(function() return #tasks == 8 end)
expect("偏好 auto · 实际 unicode 1")
api.nvim_buf_set_lines(second, 0, -1, false, { "", "$f$" })
api.nvim_exec_autocmds("TextChanged", { buffer = second })
wait(function() return #tasks == 9 end)
assert(tasks[8].cancelled)
success(8)
expect("unicode 1")
vim.cmd("RenderMarkdown buf_disable")
wait(function() return tasks[9].cancelled end)
success(9)
expect("Markdown 关")
toggle("unicode")
expect("无预览")
vim.cmd.buffer(first)
vim.wait(160)
ack()
expect("偏好 image · 实际 image 5")
assert(#tasks == 9)

open({ "", "$g$" })
assert(#tasks == 10)
vim.cmd("bwipeout!")
wait(function() return tasks[10].cancelled end)
success(10)
assert(api.nvim_get_current_buf() == first)
ack()
expect("image 5")
toggle("unicode")
assert(frames[#frames].cmd == "d")

-- A theme foreground takes precedence. A transparent theme with no OSC 10
-- response gets a muted fallback, and a theme change cancels stale renders.
api.nvim_set_hl(0, "Normal", { fg = 0x899bad })
toggle("image")
support()
assert(tasks[11].fg == "899BAD")
local before_theme = #frames
api.nvim_set_hl(0, "Normal", {})
api.nvim_exec_autocmds("ColorScheme", {})
wait(function() return tasks[11].cancelled and #frames > before_theme and frames[#frames].cmd == "q" end)
support()
assert(frames[#frames - 1].data == "\27]10;?\27\\")
assert(tasks[13].fg == (vim.o.background == "dark" and "ABB2BF" or "424852"))
toggle("unicode")
assert(tasks[13].cancelled)
print("Concurrency, preferences, theme colors, retries, stale jobs and cache hits passed")
