local api, fn = vim.api, vim.fn
local View = require("markdown_math.view")
local Jobs = require("markdown_math.jobs")
local png = require("markdown_math.png")

-- Keep every visible entry, even when a user chose a small idle cache.
local jobs = Jobs.new({ dpi = 288, cache_size = 2, concurrency = 2 }, function() end)
local starts, active = 0, {}
png.start = function(_, _, _, _, done)
  starts = starts + 1
  active[#active + 1] = done
  return function() error("unexpected cancellation") end
end
local function refresh(count)
  local ready = 0
  for i = 1, count do
    local pic, reason = jobs:get(tostring(i), false, "ffffff")
    assert(not reason, reason)
    if pic then ready = ready + 1 end
  end
  jobs:finish()
  return ready
end
for count = 0, 300, 2 do
  assert(refresh(300) == count)
  assert(#active == (count < 300 and 2 or 0))
  for _, done in ipairs(active) do done({ bytes = "png" }) end
  active = {}
end
assert(starts == 300 and refresh(300) == 300)
assert(refresh(2) == 2 and vim.tbl_count(jobs.cache) == 2)

-- Six adjacent cells stand in for each inline PNG. A single grid split
-- across a line break loses the exact pattern, even if status counts match.
vim.o.lines, vim.o.columns = 75, 120
vim.wo.number, vim.wo.wrap, vim.wo.conceallevel = true, true, 3
local buf, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
local data = { "# Title", string.rep("中", 56) .. "$x^2$ 中文\t$y$" }
for i = 1, 10 do
  data[#data + 1] = "  多式 " .. ("$x_" .. i .. "$，"):rep(12) .. "末尾"
end
api.nvim_buf_set_lines(buf, 0, -1, false, data)
local tick = api.nvim_buf_get_changedtick(buf)
local state = { buf = buf, tick = tick, pref = "image" }
local pic = { width = 60, height = 20 }
local chunks = { { { "ABCDEF", "Special" } } }
local services = {
  opts = { dpi = 288 },
  picture = function() return pic end,
  kitty = { place = function(_, _, cols, rows)
    assert(cols == 6 and rows == 1)
    return chunks
  end },
}
local view = View.new(win, buf)
local function verify(windows, total)
  vim.cmd("redraw!")
  for _, v in ipairs(windows) do
    v:update(state, services)
    assert(not v.reason and not v.pending, v.reason)
    assert(v.counts.image + v.counts.source == 122, vim.inspect(v.counts))
  end
  vim.cmd("redraw!")
  local count = 0
  for r = 1, vim.o.lines - 2 do
    local line = {}
    for c = 1, vim.o.columns do line[c] = fn.screenstring(r, c) end
    local _, found = table.concat(line):gsub("ABCDEF", "")
    count = count + found
  end
  assert(count == total, ("complete images: %d, expected %d"):format(count, total))
  assert(#chunks[1] == 1 and api.nvim_buf_get_changedtick(buf) == tick)
end

verify({ view }, 122)
vim.o.columns = 89
verify({ view }, 122)
vim.wo.showbreak, vim.wo.linebreak, vim.wo.breakindent = ">>", true, true
verify({ view }, 122)
vim.o.columns = 144
vim.cmd("vsplit")
local split = View.new(api.nvim_get_current_win(), buf)
api.nvim_win_set_cursor(split.win, { 3, 0 })
verify({ view, split }, 232)
assert(split.counts.source == 12 and view.counts.source == 0)
for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, split.ns, 0, -1, { details = true })) do
  assert(not mark[4].virt_lines, "unexpected duplicate preview")
  if mark[2] == 2 then assert(not mark[4].virt_text) end
end
split:close()
vim.cmd("close")
verify({ view }, 122)
view:close()
assert(vim.deep_equal(api.nvim_buf_get_lines(buf, 0, -1, false), data))
print("Dense image queue, wrapped grids, resizing, split cursors and cleanup passed")
