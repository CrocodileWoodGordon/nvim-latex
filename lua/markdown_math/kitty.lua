-- Kitty virtual placements follow the text grid. No cursor movement, global
-- image delete, local paths, or assumptions about the SSH endpoint.
local api = vim.api
local Kitty = {}
Kitty.__index = Kitty

local esc = "\27"
local next_id = (vim.uv.hrtime() + vim.fn.getpid() * 65537) % 0xfffffe

local function new_id()
  next_id = next_id % 0xfffffe + 1
  return next_id
end

-- First 64 entries in Kitty's rowcolumn-diacritics.txt (zero-based).
local marks = {
  0x305, 0x30D, 0x30E, 0x310, 0x312, 0x33D, 0x33E, 0x33F,
  0x346, 0x34A, 0x34B, 0x34C, 0x350, 0x351, 0x352, 0x357,
  0x35B, 0x363, 0x364, 0x365, 0x366, 0x367, 0x368, 0x369,
  0x36A, 0x36B, 0x36C, 0x36D, 0x36E, 0x36F, 0x483, 0x484,
  0x485, 0x486, 0x487, 0x592, 0x593, 0x594, 0x595, 0x597,
  0x598, 0x599, 0x59C, 0x59D, 0x59E, 0x59F, 0x5A0, 0x5A1,
  0x5A8, 0x5A9, 0x5AB, 0x5AC, 0x5AF, 0x5C4, 0x610, 0x611,
  0x612, 0x613, 0x614, 0x615, 0x616, 0x617, 0x657, 0x658,
}
for i, code in ipairs(marks) do
  marks[i] = vim.fn.nr2char(code)
end

local placeholder = vim.fn.nr2char(0x10eeee)
local function cells(cols, rows, hl)
  local lines = {}
  for r = 1, rows do
    local line = {}
    for c = 1, cols do
      line[c] = placeholder .. marks[r] .. marks[c]
    end
    lines[r] = { { table.concat(line), hl } }
  end
  return lines
end

local function transport()
  local uis = api.nvim_list_uis()
  if #uis > 1 then
    return nil, "多个 UI 无法隔离图片"
  end
  local ui = uis[1]
  if not ui or not ui.stdout_tty or ui.stdin_tty == false or not api.nvim_ui_send then
    return nil, "无可用 TUI"
  end
  local term = vim.env.TERM or ""
  if term == "dumb" or term == "linux" or vim.env.TERM_PROGRAM == "Apple_Terminal"
    or (term:match("^screen") and not vim.env.TMUX) then
    return nil, "终端不适合发送 Kitty 查询"
  end
  if not vim.o.termguicolors then
    return nil, "图片需要真彩色 termguicolors"
  end
  if vim.fn.strdisplaywidth(placeholder .. marks[1] .. marks[1]) ~= 1 then
    return nil, "图片占位符宽度不兼容"
  end
  return ui.chan
end

function Kitty.new(timeout, changed)
  return setmetatable({
    timeout = timeout, changed = changed, requests = {}, images = {}, slots = {},
  }, Kitty)
end

function Kitty:write(data)
  if self.tmux then
    data = esc .. "Ptmux;" .. data:gsub(esc, esc .. esc) .. esc .. "\\"
  end
  return pcall(api.nvim_ui_send, data)
end

function Kitty:send(payload)
  return self:write(esc .. "_G" .. payload .. esc .. "\\")
end

-- OSC 10 color components can be 1 to 4 hex digits each.
local function foreground(sequence)
  local r, g, b = sequence:match("^\27%]10;rgb:(%x+)/(%x+)/(%x+)$")
  if not r or #r > 4 or #g > 4 or #b > 4 then return end
  local function byte(value)
    return math.floor(tonumber(value, 16) * 255 / (16 ^ #value - 1) + 0.5)
  end
  return byte(r) * 65536 + byte(g) * 256 + byte(b)
end

function Kitty:cancel(id)
  local request = self.requests[id]
  if not request then
    return
  end
  self.requests[id] = nil
  if self.color_query == id then self.color_query = nil end
  if not request.timer:is_closing() then
    request.timer:close()
  end
  if not next(self.requests) then
    api.nvim_del_autocmd(self.listener)
    self.listener = nil
  end
end

function Kitty:reply(id, fields, status)
  local request = self.requests[id]
  if request then
    self:cancel(id)
    request.done(fields, status)
    self.changed()
  end
end

function Kitty:listen(id, done)
  if not self.listener then
    self.listener = api.nvim_create_autocmd("TermResponse", {
      callback = function(ev)
        local data = ev.data or {}
        if data.chan ~= self.chan or type(data.sequence) ~= "string" then
          return
        end
        if self.color_query then
          local fg = foreground(data.sequence)
          if fg then
            self.foreground, self.color_query = fg, nil
            return
          end
        end
        local header, status = data.sequence:match("^\27_G([^;]+);([^\27]*)")
        if header then
          local fields = {}
          for field in header:gmatch("[^,]+") do
            local key, value = field:match("^(%a)=(%w+)$")
            if key then
              fields[key] = value
            end
          end
          if fields.i and fields.i:match("^%d+$") then
            self:reply(tonumber(fields.i), fields, status)
          end
        end
      end,
    })
  end
  self.requests[id] = {
    done = done,
    timer = vim.defer_fn(function() self:reply(id, {}, "timeout") end, self.timeout),
  }
end

function Kitty:probe(feature)
  local id = new_id()
  self.query = id
  self:listen(id, function(fields, status)
    self.query = nil
    if status ~= "OK" then
      local stage = feature and "Kitty 虚拟放置查询" or "Kitty 查询"
      self.error = stage .. (status == "timeout" and "超时" or "被拒绝")
      if self.tmux then
        self.error = self.error .. (self.passthrough and "，tmux 透传已开，请检查回包或嵌套会话"
          or "，请在当前窗格检查 tmux show-options -Apv allow-passthrough")
      end
    elseif not feature then
      self:probe(true)
    elseif fields.e == "T" and fields.U == "1" then
      self.supported = true
    else
      self.error = "终端未确认 Kitty 虚拟放置支持"
    end
  end)
  -- A transparent Normal group can inherit the terminal's foreground.
  -- Ask only after a positive KGP reply. The feature reply closes the
  -- optional color query so an unsupported OSC never delays rendering.
  if feature and self.want_foreground then
    self.color_query = id
    self:write(esc .. "]10;?" .. esc .. "\\")
  end
  local data = feature and "e=T,U=1" or "t=d,f=24,s=1,v=1;AAAA"
  if not self:send("a=q,i=" .. id .. "," .. data) then
    self:reply(id, {}, "send")
  end
end

-- The effective option may be overridden for just this pane. Only a
-- definite "off" short-circuits the protocol query. A positive option
-- alone says nothing about the terminal or the return path.
function Kitty:check_pane()
  local pane = vim.env.TMUX_PANE
  if not self.tmux or not pane or not pane:match("^%%%d+$") or not vim.system then
    return self:probe(false)
  end
  local check = {}
  self.check = check
  local command = { "tmux", "show-options", "-Apv", "-t", pane, "allow-passthrough" }
  local ok, process = pcall(vim.system, command, {
    text = true, stderr = false, timeout = math.min(self.timeout, 500),
  }, vim.schedule_wrap(function(result)
    if self.check ~= check then return end
    self.check = nil
    local value = result.code == 0 and vim.trim(result.stdout or "") or ""
    if value == "off" then
      self.error = "tmux 当前窗格 allow-passthrough=off，已阻止图片透传"
    else
      self.passthrough = value == "on" or value == "all"
      self:probe(false)
    end
    self.changed()
  end))
  if ok then
    check.process = process
  else
    self.check = nil
    self:probe(false)
  end
end

function Kitty:status()
  if self.check then return "正在检查 tmux 透传" end
  if self.supported then
    return self.tmux and "Kitty 可用 (tmux)" or "Kitty 可用"
  end
  return self.error or (self.query and "Kitty 探测中" or "未探测")
end

function Kitty:ready(want_foreground)
  if not self.needed then
    self.needed = true
    if not self.supported and not self.error and not self.query and not self.check then
      self.chan, self.error = transport()
      self.tmux = vim.env.TMUX ~= nil
      if self.chan then
        self.want_foreground = want_foreground
        self:check_pane()
      end
    end
  end
  return self.supported, self.error
end

-- Keep Unicode visible until the terminal has actually acknowledged a=T.
function Kitty:place(pic, cols, rows)
  local key = pic.key .. ":" .. cols .. ":" .. rows
  local entry = self.images[key]
  if entry then
    entry.used = true
    return entry.lines, entry.error
  end
  local id = new_id()
  local slot = 1
  while self.slots[slot] do
    slot = slot + 1
  end
  self.slots[slot] = true
  entry = { id = id, slot = slot, used = true }
  self.images[key] = entry
  self:listen(id, function(_, status)
    if status == "OK" then
      local hl = "MarkdownMathImage" .. slot
      api.nvim_set_hl(0, hl, { fg = id, nocombine = true })
      entry.lines = cells(cols, rows, hl)
    else
      entry.error = status == "timeout" and "Kitty 图片确认超时" or "Kitty 放置失败"
      self:send("a=d,d=I,q=2,i=" .. id)
    end
  end)
  local header = ("a=T,t=d,f=100,U=1,i=%d,c=%d,r=%d,"):format(id, cols, rows)
  local data = vim.base64.encode(pic.bytes)
  for pos = 1, #data, 4096 do
    local more = pos + 4096 <= #data and "1" or "0"
    if not self:send(header .. "m=" .. more .. ";" .. data:sub(pos, pos + 4095)) then
      self:reply(id, {}, "send")
      break
    end
    header = ""
  end
end

-- The controller visits every visible window before sweeping. A split can
-- stop displaying an image without deleting a sibling's virtual placement.
function Kitty:finish()
  if not self.needed and self.check then
    local process = self.check.process
    self.check = nil
    if process then pcall(process.kill, process, 9) end
  end
  if not self.needed and self.query then
    self:cancel(self.query)
    self.query = nil
  end
  self.needed = false
  for key, entry in pairs(self.images) do
    if not entry.used then
      self:cancel(entry.id)
      self:send("a=d,d=I,q=2,i=" .. entry.id)
      self.slots[entry.slot] = nil
      self.images[key] = nil
    else
      entry.used = false
    end
  end
end

function Kitty:reset()
  self.needed = false
  for _, entry in pairs(self.images) do
    entry.used = false
  end
  self:finish()
  self.chan, self.supported, self.error, self.passthrough = nil, nil, nil, nil
  self.foreground, self.want_foreground = nil, nil
end

return Kitty
