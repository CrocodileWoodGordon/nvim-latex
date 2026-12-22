local png = require("markdown_math.png")
local Jobs = {}
Jobs.__index = Jobs

-- Visible images must stay pinned while jobs finish, even with a tiny LRU.
-- Bound the active set separately for pathological single-line documents.
local max_visible = 512

function Jobs.new(opts, changed)
  return setmetatable({
    opts = opts, changed = changed, cache = {}, active = {}, wanted = {}, queue = {}, clock = 0,
  }, Jobs)
end

function Jobs:available()
  if self.ok == nil then
    self.ok, self.reason = png.check()
  end
  return self.ok, self.reason
end

function Jobs:retry()
  self.ok, self.reason = nil, nil
  for key, entry in pairs(self.cache) do
    if entry.reason then
      self.cache[key] = nil
    end
  end
end

-- Each pass collects the union of all visible views' subscriptions. A fresh
-- job object is a generation token even when the same key is requested again.
function Jobs:get(tex, block, fg)
  local key = self.opts.dpi .. (self.opts.bold and "b" or "n") .. (self.opts.width_percent or png.default_width_percent)
    .. fg .. (block and "B" or "I") .. tex
  if not self.wanted[key] then
    if #self.queue >= max_visible then
      return nil, "当前视口公式过多"
    end
    self.wanted[key] = true
    self.queue[#self.queue + 1] = { key = key, tex = tex, block = block, fg = fg }
  end
  local entry = self.cache[key]
  if entry then
    self.clock = self.clock + 1
    entry.used = self.clock
    return entry.pic, entry.reason
  end
end

function Jobs:start(job)
  self.active[job.key] = job
  job.cancel = png.start(job.tex, job.block, job.fg, self.opts, function(pic, reason)
    if self.active[job.key] ~= job then
      return
    end
    self.active[job.key] = nil
    if pic then
      pic.key = job.key
    else
      reason = reason or "图片生成无输出"
    end
    self.clock = self.clock + 1
    self.cache[job.key] = { pic = pic, reason = reason, used = self.clock }
    self.changed()
  end)
end

function Jobs:finish()
  local count = 0
  for key, job in pairs(self.active) do
    if self.wanted[key] then
      count = count + 1
    else
      self.active[key] = nil
      job.cancel()
    end
  end
  for _, job in ipairs(self.queue) do
    if count >= self.opts.concurrency then
      break
    end
    if not self.cache[job.key] and not self.active[job.key] then
      self:start(job)
      count = count + 1
    end
  end
  local excess = vim.tbl_count(self.cache) - math.max(self.opts.cache_size, #self.queue)
  if excess > 0 then
    local keys = vim.tbl_keys(self.cache)
    table.sort(keys, function(a, b) return self.cache[a].used < self.cache[b].used end)
    for _, key in ipairs(keys) do
      if excess == 0 then break end
      if not self.wanted[key] then
        self.cache[key] = nil
        excess = excess - 1
      end
    end
  end
  self.queue, self.wanted = {}, {}
end

return Jobs
