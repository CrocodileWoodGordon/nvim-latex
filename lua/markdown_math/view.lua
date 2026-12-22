local api, fn = vim.api, vim.fn
local parse = require("markdown_math.parse")
local math_parser = require("markdown_math.math")
local View = {}
View.__index = View

-- Namespaces are never destroyed by Nvim. Reuse a bounded set of slots
-- across closed windows, but keep simultaneous splits independent.
local free = {}
local allocated = 0

function View.new(win, buf)
  local ns = table.remove(free)
  if not ns then
    allocated = allocated + 1
    ns = api.nvim_create_namespace("markdown_math." .. allocated)
  end
  api.nvim__ns_set(ns, { wins = { win } })
  return setmetatable({ ns = ns, win = win, buf = buf }, View)
end

function View:close()
  if api.nvim_buf_is_loaded(self.buf) then
    api.nvim_buf_clear_namespace(self.buf, self.ns, 0, -1)
  end
  free[#free + 1] = self.ns
end

local function push(plan, row, col, opts, wrap_cols)
  opts.priority = 220
  opts.undo_restore = false
  plan[#plan + 1] = { row, col, opts, wrap_cols }
end

local function pad(n)
  return { string.rep(" ", n), "Normal" }
end

local function prefix(lines, n)
  if n > 0 then
    for _, line in ipairs(lines) do
      table.insert(line, 1, pad(n))
    end
  end
  return lines
end

-- Ask the locked renderer how many cells it allocated to this span. In
-- 8.13 the measurement can differ from the highlighter's conceal offsets.
local function table_width(item, source, width)
  local manager = package.loaded["render-markdown.request.context"]
  if manager and manager.get then
    local ok, cells = pcall(function()
      local context = manager.get(api.nvim_get_current_buf())
      return context:width({
        text = source:sub(item.col + 1, item.end_col),
        start_row = item.row, start_col = item.col,
        end_row = item.end_row, end_col = item.end_col,
      })
    end)
    if ok and type(cells) == "number" and cells >= 0 then
      return cells
    end
  end
  return width
end

local function dimensions(pic, block, available, dpi)
  -- Approximate a terminal cell as 2.1 times taller than wide and round
  -- to the nearest grid size. Kitty fits the image proportionally.
  local function columns(rows)
    return math.max(1, math.floor(2.1 * rows * pic.width / pic.height + 0.5))
  end
  local rows = 1
  if block then
    rows = math.min(6, math.max(1, math.floor(pic.height * 6 / dpi + 0.5)))
  end
  local cols = columns(rows)
  local limit = math.min(available, 64)
  if cols > limit and rows > 1 then
    rows = math.max(1, math.floor(rows * limit / cols))
    cols = columns(rows)
  end
  if cols <= limit then
    return cols, rows
  end
end

-- Replace the contents of the existing lines, without using conceal_lines:
-- j/k can still land on each original line of a multi-line expression.
local function replace(plan, item, lines, indent, wrap_cols)
  local height = item.end_row - item.row + 1
  local start = math.max(0, math.floor((height - #lines) / 2))
  for offset = 0, height - 1 do
    local row = item.row + offset
    local col = offset == 0 and item.col or 0
    local chunks = lines[offset - start + 1]
    if chunks and offset > 0 and indent > 0 then
      table.insert(chunks, 1, pad(indent))
    end
    local opts = {
      end_row = row,
      end_col = row == item.end_row and item.end_col or #fn.getline(row + 1),
      conceal = "",
      virt_text = chunks,
      virt_text_pos = "inline",
      hl_mode = "replace",
    }
    if offset == height - 1 and #lines > height then
      opts.virt_lines = prefix(vim.list_slice(lines, height + 1), indent)
    end
    push(plan, row, col, opts, wrap_cols)
  end
end

local function visible(items, top, bottom)
  -- Binary search on non-overlapping ranges, including partially visible blocks.
  local low, high = 1, #items + 1
  while low < high do
    local mid = math.floor((low + high) / 2)
    if items[mid].end_row < top then
      low = mid + 1
    else
      high = mid
    end
  end
  local index = low - 1
  return function()
    index = index + 1
    local item = items[index]
    while item and item.row <= bottom do
      local last = fn.foldclosedend(item.row + 1)
      if last < 0 and fn.foldclosed(item.end_row + 1) < 0 then
        return item
      end
      index = index + 1
      item = items[index]
    end
  end
end

local function image(item, services, available)
  local pic, failure = services:picture(item)
  if not pic then return nil, nil, failure end
  local cols, rows = dimensions(pic, item.block, available, services.opts.dpi)
  if not cols then
    if item.in_table then return nil, nil, "公式图片超过表格列宽" end
    if available >= 64 then return nil, nil, "公式图片超过 64 列" end
    if not vim.wo.wrap then return nil, nil, "行尾空间不足，可用 :setlocal wrap 开启折行" end
    return nil, nil, "公式图片过宽，可加宽窗口"
  end
  local lines, err = services.kitty:place(pic, cols, rows)
  return lines, cols, err
end

local function build(view, state, services, info)
  local width = info.width - info.textoff
  local cursor = fn.line(".") - 1
  local plan, counts = {}, { image = 0, unicode = 0, source = 0, cursor = 0 }
  local reason, pending
  if width < 1 or info.leftcol ~= 0 or vim.wo.diff then
    return plan, counts, "视图不适合预览"
  end
  local wrap = vim.wo.wrap
  local continuation = width - fn.strdisplaywidth(vim.wo.showbreak)
  local source, row, byte, column, line_width
  local top, bottom = info.topline - 1, info.botline - 1
  if cursor == bottom + 1 then bottom = cursor end
  if view.items_tick ~= state.tick or top < view.first or bottom > view.last then
    local margin = math.max(64, info.height)
    view.first, view.last = math.max(0, top - margin), bottom + margin
    view.items = parse.scan(state.buf, view.first, view.last)
    view.items_tick = state.tick
  end
  for item in visible(view.items, top, bottom) do
    -- The cursor exposes the whole expression, including block delimiters.
    -- No image subscription or preview line is needed for visible source.
    local current = item.row <= cursor and cursor <= item.end_row
    local show_source = current or vim.wo.conceallevel < 2
    if current then counts.cursor = counts.cursor + 1 end
    if not show_source and item.text == nil then
      local text, tex = math_parser.convert(item.body)
      item.text, item.tex = text or false, tex
    end
    if row ~= item.row then
      source, row, byte, column = fn.getline(item.row + 1), item.row, 0, 0
      line_width = continuation - (vim.wo.breakindent and fn.indent(row + 1) or 0)
    end
    local indent = column + fn.strdisplaywidth(source:sub(byte + 1, item.col), column)
    local original = fn.strdisplaywidth(source:sub(item.col + 1, item.end_col), indent)
    if item.in_table and not show_source then
      original = table_width(item, source, original)
    end
    local can_wrap = wrap and not item.block and not item.in_table
    local available = can_wrap and line_width or width - indent
    if item.in_table then
      available = math.min(available, original)
    end

    local lines, used, failure
    if not show_source and state.pref ~= "unicode" and item.tex then
      lines, used, failure = image(item, services, available)
      if not lines and not failure then
        pending = true
      end
    end
    local kind = "source"
    if lines then
      kind = "image"
      -- Only table and block padding can mutate the shared placement.
      if item.in_table or (item.block and indent > 0) then lines = vim.deepcopy(lines) end
    elseif not show_source and item.text then
      used = fn.strdisplaywidth(item.text)
      if not item.in_table or used <= original then
        kind = "unicode"
        lines = { { { item.text, "Normal" } } }
      else
        failure = "表格空间不足"
      end
    elseif not show_source then
      failure = "有公式超出安全语法或长度限制"
    end
    reason = reason or failure
    counts[kind] = counts[kind] + 1

    if not lines then
      -- Override lower-priority Markdown escape conceal on source lines.
      push(plan, item.row, item.col, { end_row = item.end_row, end_col = item.end_col, conceal = false })
    else
      if item.in_table and original > used then
        table.insert(lines[1], pad(original - used))
      end
      replace(plan, item, lines, item.block and indent or 0, can_wrap and kind == "image" and used or nil)
    end
    byte = item.end_col
    column = indent + (lines and not item.in_table and used or original)
  end
  return plan, counts, reason, pending
end

-- Install the complete line first: 'linebreak' can wrap a word earlier
-- when a later replacement changes its width. In Nvim 0.13 screenpos()
-- reports the last occupied cell of an inline mark on its final screen row.
-- If only the tail fits there, pad the previous row and keep the grid whole.
local function apply(view, plan, info)
  api.nvim_buf_clear_namespace(view.buf, view.ns, 0, -1)
  local inline = {}
  for index, mark in ipairs(plan) do
    local id = api.nvim_buf_set_extmark(view.buf, view.ns, mark[1], mark[2], mark[3])
    if mark[4] then inline[index] = id end
  end
  if not next(inline) then return end
  local left = info.wincol + info.textoff
  local showbreak = fn.strdisplaywidth(vim.wo.showbreak)
  for index, mark in ipairs(plan) do
    local row, col, opts, cols = unpack(mark)
    if cols then
      local pos = fn.screenpos(view.win, row + 1, col + 1)
      local tail = pos.endcol - left + 1
      local prefix_width = showbreak + (vim.wo.breakindent and fn.indent(row + 1) or 0)
      if prefix_width > 0 and tail < cols + prefix_width and pos.row > fn.screenpos(view.win, row + 1, 1).row then
        tail = tail - prefix_width
      end
      if tail > 0 and tail < cols then
        opts = vim.deepcopy(opts)
        opts.id = inline[index]
        table.insert(opts.virt_text, 1, pad(cols - tail))
        api.nvim_buf_set_extmark(view.buf, view.ns, row, col, opts)
      end
    end
  end
end

function View:update(state, services)
  return api.nvim_win_call(self.win, function()
    local info = fn.getwininfo(self.win)[1]
    local plan, counts, reason, pending = build(self, state, services, info)
    self.counts, self.reason, self.pending = counts, reason, pending
    local layout = { info.width, info.textoff, info.topline, info.botline, info.skipcol,
      vim.wo.wrap, vim.wo.linebreak, vim.wo.showbreak, vim.wo.breakindent, vim.wo.breakindentopt }
    if self.tick == state.tick and vim.deep_equal(layout, self.layout) and vim.deep_equal(plan, self.plan) then
      return false
    end
    apply(self, plan, info)
    self.tick, self.plan, self.layout = state.tick, plan, layout
    return true
  end)
end

return View
