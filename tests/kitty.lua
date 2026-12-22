local api = vim.api
local Kitty = require("markdown_math.kitty")
local esc = "\27"
local writes = {}
local tty = { stdout_tty = true, chan = 22 }
local uis = {}
api.nvim_list_uis = function() return uis end
api.nvim_ui_send = function(s) writes[#writes + 1] = s end
vim.env.TERM, vim.env.TERM_PROGRAM, vim.env.TMUX = "xterm-kitty", nil, nil
vim.env.KITTY_WINDOW_ID, vim.env.SSH_TTY, vim.env.DISPLAY = "1", "/dev/pts/mock", nil
vim.o.termguicolors = true

local function respond(id, status, extra, chan)
  local sequence = ("\27_Gi=%d%s;%s"):format(id, extra or "", status)
  api.nvim_exec_autocmds("TermResponse", { data = { chan = chan or 22, sequence = sequence } })
end

local changes = 0
local k = Kitty.new(80, function() changes = changes + 1 end)
local function fail_without_query()
  k:reset()
  local ok, reason = k:ready()
  assert(not ok and reason and #writes == 0)
end
fail_without_query()
uis = { tty, tty }
fail_without_query()
uis = { { chan = 51, stdout_tty = false } }
fail_without_query()
uis = { tty }
vim.env.TERM_PROGRAM = "Apple_Terminal"
fail_without_query()
vim.env.TERM_PROGRAM = nil
vim.o.termguicolors = false
fail_without_query()
vim.o.termguicolors = true
local function start()
  k:reset()
  assert(not k:ready() and k.query)
  return k.query
end
local id = start()
assert(writes[1] == ("\27_Ga=q,i=%d,t=d,f=24,s=1,v=1;AAAA\27\\"):format(id))
respond(id, "OK", nil, 78)
respond(id + 1, "OK")
respond(id, "OK", "0")
api.nvim_exec_autocmds("TermResponse", { data = { chan = 22, sequence = "\27[?62c" } })
assert(k.query == id and not k.supported and changes == 0)
respond(id, "EINVAL:private data")
assert(not k.query and not k.supported and k.error:find("拒绝") and not k.error:find("private"))
respond(id, "OK")
assert(changes == 1)
id = start()
respond(id, "OK")
assert(k.query ~= id)
respond(k.query, "OK", ",e=T")
assert(k.error and not k.supported)
id = start()
respond(id, "OK")
respond(k.query, "OK", ",U=1")
assert(k.error and not k.supported)
id = start()
respond(id + 1, "OK")
assert(vim.wait(300, function() return not k.query end))
assert(k.error:find("超时"))
respond(id, "OK")
assert(not k.supported)
id = start()
k:finish()
k:finish()
assert(not k.query)
respond(id, "OK")
assert(not k.supported)
local function success()
  local query = start()
  respond(query, "OK")
  assert(writes[#writes]:find("e=T,U=1", 1, true))
  respond(k.query, "OK", ",U=1,e=T")
  assert(k:ready())
end
success()
local function picture()
  local pic = { key = "unique", bytes = "\137PNG\r\n\26\n" .. string.rep("a", 7200) }
  local index = #writes
  assert(not k:place(pic, 9, 3))
  local header = writes[index + 1]
  assert(header:find("a=T,t=d,f=100,U=1", 1, true) and header:find("c=9,r=3,m=1;", 1, true))
  assert(writes[#writes]:find("m=0;", 1, true) and #writes - index == 3)
  return pic, tonumber(header:match("i=(%d+)")), index
end
local pic, image, index = picture()
local data = {}
for n = index + 1, #writes do
  local part = writes[n]:match(";(.-)\27\\$")
  assert(#part <= 4096 and #part % 4 == 0)
  data[#data + 1] = part
end
assert(vim.base64.decode(table.concat(data)) == pic.bytes)
respond(image + 200, "OK")
assert(not k:place(pic, 9, 3))
respond(image, "OK")
local lines = k:place(pic, 9, 3)
assert(#lines == 3 and vim.fn.strdisplaywidth(lines[1][1][1]) == 9)
assert(api.nvim_get_hl(0, { name = lines[1][1][2] }).fg == image)
k:finish()
k:place(pic, 9, 3)
k:finish()
assert(#writes == index + 3) -- Still needed by a visible window.
k:finish()
assert(writes[#writes] == ("\27_Ga=d,d=I,q=2,i=%d\27\\"):format(image))
assert(not next(k.images) and not next(k.requests) and not k.listener)

pic, image = picture()
respond(image, "ERROR:secret")
local _, error_msg = k:place(pic, 9, 3)
assert(error_msg and not error_msg:find("secret", 1, true))
k:reset()
success()
pic, image = picture()
assert(vim.wait(300, function() return not k.listener end))
respond(image, "OK")
assert(not k:place(pic, 9, 3))
k:reset()
vim.env.TMUX, vim.env.TMUX_PANE = "mock", nil
local start_tmux = #writes
success()
pic, image = picture()
respond(image, "OK")
assert(k:place(pic, 9, 3))
k:reset()
for n = start_tmux + 1, #writes do
  assert(vim.startswith(writes[n], esc .. "Ptmux;\27\27_G") and vim.endswith(writes[n], "\27\27\\\27\\"))
end
start()
assert(vim.wait(300, function() return k.error ~= nil end))
assert(k.error:find("tmux"))
k:reset()
assert(not next(k.images) and not next(k.slots) and not k.listener)

-- Read only this pane's inherited setting. No tmux server is contacted.
local system = vim.system
local pending
vim.env.TMUX_PANE = "%37"
vim.system = function(cmd, opts, done)
  assert(vim.deep_equal(cmd, { "tmux", "show-options", "-Apv", "-t", "%37", "allow-passthrough" }))
  assert(opts.timeout > 0 and opts.stderr == false)
  pending = { done = done, kill = function(self) self.killed = true end }
  return pending
end
local start_writes = #writes
assert(not k:ready() and k.check)
k:finish()
pending.done({ code = 0, stdout = "off\n" })
assert(vim.wait(300, function() return k.error ~= nil end))
assert(k:status():find("allow-passthrough=off", 1, true) and #writes == start_writes)
assert(not k:ready() and not k.check and not k.query)
k:reset()
assert(not k:ready() and k.check)
k:finish()
k:finish()
assert(pending.killed)
pending.done({ code = 0, stdout = "on\n" })
vim.wait(15)
assert(not k.query and #writes == start_writes)
for _, result in ipairs({ { code = 0, stdout = "on\n" }, { code = 0, stdout = "all\n" }, { code = 1 } }) do
  k:reset()
  assert(not k:ready() and k.check)
  pending.done(result)
  assert(vim.wait(300, function() return k.query ~= nil end))
  assert(not k.supported)
  respond(k.query, "OK")
  respond(k.query, "OK", ",U=1,e=T")
  assert(k:ready())
end
k:reset()
vim.system = system

-- OSC 10 is optional and scoped to the second probe on the same UI.
vim.env.TMUX_PANE = nil
local function color_reply(rgb, chan)
  api.nvim_exec_autocmds("TermResponse", { data = { chan = chan or 22, sequence = "\27]10;rgb:" .. rgb } })
end
assert(not k:ready(true))
respond(k.query, "OK")
assert(writes[#writes - 1] == esc .. "Ptmux;\27\27]10;?\27\27\\\27\\")
color_reply("ffff/ffff/ffff", 41)
color_reply("12345/00/00")
assert(not k.foreground)
color_reply("a0a0/a8a8/b7b7")
respond(k.query, "OK", ",U=1,e=T")
assert(k:ready() and k.foreground == 0xa0a8b7)
k:reset()
assert(not k.foreground and not k:ready(true))
respond(k.query, "OK")
respond(k.query, "OK", ",U=1,e=T")
color_reply("ff/ff/ff")
assert(k:ready() and not k.foreground and not k.listener)
k:reset()
print("KGP queries, foreground, replies, PNG chunks, cleanup and tmux wrapping passed")
