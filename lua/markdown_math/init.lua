local api = vim.api
local View = require("markdown_math.view")
local Jobs = require("markdown_math.jobs")
local Kitty = require("markdown_math.kitty")
local png = require("markdown_math.png")

local M = {}
local Controller = {}
Controller.__index = Controller
local instance
local commands = { "auto", "image", "unicode", "status" }

local function markdown(buf)
  return api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" and vim.bo[buf].filetype == "markdown"
end

local function enabled(state)
  -- The upstream global get() stays true after buf_disable. Read the
  -- existing per-buffer flag when available, never create or mutate it.
  local rm = package.loaded["render-markdown.state"]
  local config = rm and rm.cache and rm.cache[state.buf]
  if config then
    return config.enabled
  end
  return state.rendered ~= false
end

local function normal()
  local mode = api.nvim_get_mode().mode
  return mode == "n" or mode == "c"
end

function Controller:request(recheck)
  if self.closed or self.scheduled then
    return
  end
  self.scheduled = true
  vim.schedule(function()
    self.scheduled = false
    if not self.closed then
      self:refresh(recheck)
    end
  end)
end

function Controller:picture(item)
  local ok, reason = self.jobs:available()
  if not ok then
    return nil, reason
  end
  ok, reason = self.kitty:ready(self.fg == nil)
  if not ok then
    return nil, reason
  end
  local fg = self.fg or self.kitty.foreground or (vim.o.background == "dark" and 0xabb2bf or 0x424852)
  return self.jobs:get(item.tex, item.block, ("%06X"):format(fg))
end

function Controller:drop(win)
  local view = self.views[win]
  if view then
    view:close()
    self.views[win] = nil
  end
end

function Controller:clear()
  for win in pairs(self.views) do
    self:drop(win)
  end
  self.kitty:finish()
  self.jobs:finish()
end

function Controller:refresh(recheck)
  if not normal() or self.suspended then
    self:clear()
    return
  end
  local wanted = {}
  self.fg = self.opts.foreground or api.nvim_get_hl(0, { name = "Normal", link = false }).fg
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    local buf = api.nvim_win_get_buf(win)
    local state = self.buffers[buf]
    if state and markdown(buf) and enabled(state) and state.cleared[win] ~= true
        and api.nvim_win_get_config(win).relative == "" then
      -- Only this synchronous pass may write marks. Job callbacks merely
      -- cache immutable results and schedule another pass on current state.
      state.tick = api.nvim_buf_get_changedtick(buf)
      if self.views[win] and self.views[win].buf ~= buf then
        self:drop(win)
      end
      local view = self.views[win] or View.new(win, buf)
      self.views[win], wanted[win] = view, true
      local changed = view:update(state, self)
      if changed and not recheck then
        -- Conceal and virtual lines can change the bottom of the viewport.
        -- Re-evaluate once, never spin if a partially visible line moves.
        self:request(true)
      end
      if state.manual and view.reason and win == api.nvim_get_current_win() then
        state.manual = nil
        vim.notify("MarkdownMath · " .. view.reason .. "。检查链路和依赖后用 :MarkdownMath image 重试",
          vim.log.levels.WARN)
      elseif not view.pending and (view.counts.image > 0 or view.counts.cursor > 0) then
        state.manual = nil
      end
    end
  end
  for win in pairs(self.views) do
    if not wanted[win] then
      self:drop(win)
    end
  end
  self.kitty:finish()
  self.jobs:finish()
end

function Controller:status(state)
  local view = self.views[api.nvim_get_current_win()]
  local actual = {}
  local reason
  if view and view.buf == state.buf and enabled(state) then
    for _, kind in ipairs({ "image", "unicode", "source" }) do
      if view.counts[kind] > 0 then
        actual[#actual + 1] = kind .. " " .. view.counts[kind]
      end
    end
    reason = view.reason or (view.pending and "等待图片")
  end
  local jobs = self.jobs
  local parts = {
    "偏好 " .. state.pref,
    "实际 " .. (#actual > 0 and table.concat(actual, " / ") or "无预览"),
    enabled(state) and "Markdown 开" or "Markdown 关",
    self.kitty:status(),
    "依赖 " .. (jobs.ok and "命令可用" or jobs.reason or "未检查"),
  }
  if reason and reason ~= self.kitty.error and reason ~= jobs.reason then
    parts[#parts + 1] = reason
  end
  if view and view.buf == state.buf and view.counts.cursor > 0 then
    parts[#parts + 1] = "光标所在行或公式块显示源码"
  end
  return table.concat(parts, " · ")
end

function Controller:command(state, args)
  local action = args.fargs[1] or "status"
  if #args.fargs > 1 or not vim.tbl_contains(commands, action) then
    api.nvim_echo({ { "用法 :MarkdownMath [auto|image|unicode|status]" } }, false, {})
    return
  end
  if action == "status" then
    api.nvim_echo({ { self:status(state) } }, false, {})
    return
  end
  state.pref, state.manual = action, action == "image"
  if action ~= "unicode" then
    self.kitty:reset()
    self.jobs:retry()
  end
  self:refresh()
end

function Controller:attach(buf)
  if self.closed or not markdown(buf) then
    return
  end
  if not self.buffers[buf] then
    local state = { buf = buf, pref = "auto", cleared = {} }
    self.buffers[buf] = state
    api.nvim_buf_create_user_command(buf, "MarkdownMath", function(args)
      self:command(state, args)
    end, {
      nargs = "*",
      desc = "选择当前 Markdown 文档的公式显示方式",
      complete = function(base)
        return vim.tbl_filter(function(s) return vim.startswith(s, base) end, commands)
      end,
    })
  end
  self:request()
  return self.buffers[buf]
end

function Controller:detach(buf)
  if self.buffers[buf] then
    local timer = self.buffers[buf].recheck
    if timer and not timer:is_closing() then timer:close() end
    self.buffers[buf] = nil
    pcall(api.nvim_buf_del_user_command, buf, "MarkdownMath")
    for win, view in pairs(self.views) do
      if view.buf == buf then
        self:drop(win)
      end
    end
    self:request()
  end
end

-- render-markdown 8.13 throttles forced updates. A second switch inside
-- its debounce interval changes config.enabled but can skip both callbacks.
-- Reconcile that one case through the public render API after the burst.
local function recheck_switch(state)
  local rm = package.loaded["render-markdown.state"]
  local config = rm and rm.cache and rm.cache[state.buf]
  if not config or not config.debounce or config.debounce <= 0 then return end
  local before = config.enabled
  if state.recheck and not state.recheck:is_closing() then state.recheck:close() end
  state.recheck = vim.defer_fn(function()
    state.recheck = nil
    if markdown(state.buf) and enabled(state) ~= before and #vim.fn.win_findbuf(state.buf) > 0 then
      require("render-markdown").render({ buf = state.buf })
    end
  end, config.debounce * 2 + 20)
end

function Controller:watch()
  local group = api.nvim_create_augroup("MarkdownMath", { clear = true })
  local function on(events, callback, pattern)
    api.nvim_create_autocmd(events, { group = group, callback = callback, pattern = pattern })
  end

  on({ "BufUnload", "BufWipeout" }, function(ev) self:detach(ev.buf) end)
  local function check_filetype(ev)
    local buf = ev.buf == 0 and api.nvim_get_current_buf() or ev.buf
    if not markdown(buf) then
      self:detach(buf)
    else
      local manager = package.loaded["render-markdown.core.manager"]
      if manager and manager.attached and manager.attached(buf) then
        self:attach(buf)
      end
    end
  end
  on({ "FileType", "BufWinEnter" }, check_filetype)
  on("OptionSet", check_filetype, "buftype")
  on("OptionSet", function() self:request() end,
    { "wrap", "linebreak", "showbreak", "breakindent", "breakindentopt" })
  on("ModeChanged", function()
    if normal() then
      self:request()
    else
      self:clear()
    end
  end)
  on({ "WinScrolled", "WinResized", "VimResized", "WinEnter", "BufWinEnter", "BufWinLeave",
    "TabEnter", "CursorMoved", "TextChanged", "BufReadPost", "DiffUpdated" }, function(ev)
    if self.buffers[ev.buf] or next(self.views) then
      self:request()
    end
  end)
  on("WinClosed", function(ev)
    local win = tonumber(ev.match)
    self:drop(win)
    for _, state in pairs(self.buffers) do
      state.cleared[win] = nil
    end
    self:request()
  end)
  on({ "TabLeave", "VimSuspend" }, function(ev)
    self.suspended = ev.event == "VimSuspend"
    self:clear()
  end)
  local function reset()
    self.suspended = false
    self:clear()
    self.kitty:reset()
    self:request()
  end
  on({ "UILeave", "UIEnter", "VimResume", "ColorScheme" }, reset)
  on("OptionSet", reset, { "background", "termguicolors" })
  on("FocusGained", function()
    if vim.env.TMUX then reset() end
  end)
  on("VimLeavePre", function()
    self.closed = true
    self:clear()
    self.kitty:reset()
    for _, state in pairs(self.buffers) do
      if state.recheck and not state.recheck:is_closing() then state.recheck:close() end
    end
  end)
end

-- Return a copy for the existing render-markdown.setup call. In particular,
-- never mutate the caller's fallback options if loading this plugin fails.
function M.integrate(opts, config)
  assert(api.nvim__ns_set and vim.fn.has("nvim-0.13") == 1, "MarkdownMath 需要 Neovim 0.13")
  if not instance then
    local settings = vim.tbl_extend("force", {
      probe_timeout_ms = 1000, timeout_ms = 4000, dpi = png.default_dpi, bold = true,
      width_percent = png.default_width_percent, concurrency = 2, cache_size = 256,
    }, config or {})
    local limits = {
      probe_timeout_ms = { 1, 15000 }, timeout_ms = { 1, 15000 }, dpi = { 48, png.max_dpi },
      width_percent = { 75, 100 }, concurrency = { 1, 4 }, cache_size = { 1, 256 },
    }
    assert(type(settings.bold) == "boolean", "MarkdownMath 参数无效 bold")
    if settings.foreground ~= nil then
      assert(type(settings.foreground) == "string" and settings.foreground:match("^#%x%x%x%x%x%x$"),
        "MarkdownMath 参数 foreground 需要 #RRGGBB")
      settings.foreground = tonumber(settings.foreground:sub(2), 16)
    end
    for name, bounds in pairs(limits) do
      local value = settings[name]
      assert(type(value) == "number" and value % 1 == 0 and value >= bounds[1] and value <= bounds[2],
        "MarkdownMath 参数无效 " .. name)
    end
    local controller = setmetatable({ buffers = {}, views = {}, opts = settings }, Controller)
    local function changed() controller:request() end
    controller.jobs = Jobs.new(settings, changed)
    controller.kitty = Kitty.new(settings.probe_timeout_ms, changed)
    controller:watch()
    instance = controller
  end

  local result = vim.deepcopy(opts or {})
  result.latex = result.latex or {}
  result.latex.enabled = false
  result.on = result.on or {}
  for _, event in ipairs({ "attach", "render", "clear" }) do
    local previous = result.on[event]
    result.on[event] = function(ctx)
      if previous then previous(ctx) end
      local state = instance:attach(ctx.buf)
      if state and event ~= "attach" then
        -- Merged by request(): one clear → render cycle never toggles images.
        state.rendered = event == "render"
        if state.rendered then
          state.cleared = {}
          state.had_render = true
        else
          -- With no Markdown parser upstream never calls on.render. Its
          -- enabled flag still applies to conservative text scanning.
          if state.had_render and ctx.win then state.cleared[ctx.win] = true end
          recheck_switch(state)
        end
      end
    end
  end
  return result
end

return M
