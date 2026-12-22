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

local function push(plan, row, col, opts)
  opts.priority = 220
  opts.undo_restore = false
  plan[#plan + 1] = { row, col, opts }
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

-- render-markdown measures a table cell after Tree-sitter conceal (for
-- example the backslashes in \(x\)). Preserve that exact allocation.
local function table_width(item, source, width)
  local ns = api.nvim_get_namespaces()["nvim.treesitter.highlighter.conceal"]
  if not ns or not vim.treesitter.highlighter.active[api.nvim_get_current_buf()] then
    return width
  end
  local last = item.col
  local marks = api.nvim_buf_get_extmarks(0, ns, { item.row, item.col },
    { item.row, item.end_col - 1 }, { details = true })
  for _, mark in ipairs(marks) do
    local opts = mark[4]
    if opts.conceal and opts.end_row == item.row then
      local from, to = math.max(mark[3], last), math.min(opts.end_col, item.end_col)
      if to > from then
        width = width - fn.strdisplaywidth(source:sub(from + 1, to))
        if vim.wo.conceallevel == 2 then width = width + fn.strdisplaywidth(opts.conceal) end
        last = to
      end
    end
  end
  return width
end

local function dimensions(pic, block, available, dpi)
  local rows = block and math.min(4, math.max(2, math.ceil(pic.height * 6 / dpi))) or 1
  local cols = math.max(1, math.ceil(2 * rows * pic.width / pic.height))
  local limit = math.min(available, 64)
  if cols > limit and block then
    rows = math.max(1, math.floor(rows * limit / cols))
    cols = math.ceil(2 * rows * pic.width / pic.height)
  end
  if cols <= limit then
    return cols, rows
  end
end

-- Replace the contents of the existing lines, without using conceal_lines:
-- j/k can still land on each original line of a multi-line expression.
local function replace(plan, item, lines, indent)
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
    push(plan, row, col, opts)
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

local function build(view, state, services)
  local info = fn.getwininfo(api.nvim_get_current_win())[1]
  local width = info.width - info.textoff
  local cursor = fn.line(".") - 1
  local plan, counts = {}, { image = 0, unicode = 0, source = 0 }
  local reason, pending
  if width < 1 or info.leftcol ~= 0 or vim.wo.diff then
    return plan, counts, "视图不适合预览"
  end
  local preview, preview_row, preview_opts
  local source, row, byte, column
  local top, bottom = info.topline - 1, info.botline - 1
  if view.items_tick ~= state.tick or top < view.first or bottom > view.last then
    local margin = math.max(64, info.height)
    view.first, view.last = math.max(0, top - margin), bottom + margin
    view.items = parse.scan(state.buf, view.first, view.last)
    view.items_tick = state.tick
  end
  for item in visible(view.items, top, bottom) do
    if item.text == nil then
      local text, tex = math_parser.convert(item.body)
      item.text, item.tex = text or false, tex
    end
    local current = item.row <= cursor and cursor <= item.end_row
    local show_source = current or vim.wo.conceallevel < 2
    if row ~= item.row then
      source, row, byte, column = fn.getline(item.row + 1), item.row, 0, 0
    end
    local indent = column + fn.strdisplaywidth(source:sub(byte + 1, item.col), column)
    local original = fn.strdisplaywidth(source:sub(item.col + 1, item.end_col), indent)
    if item.in_table and not show_source then
      original = table_width(item, source, original)
    end
    local available = width - indent
    if show_source then
      available = width - 2
    elseif item.in_table then
      available = math.min(available, original)
    end

    local lines, used, failure
    if state.pref ~= "unicode" and item.tex then
      local pic
      pic, failure = services:picture(item)
      if pic then
        local cols, rows = dimensions(pic, item.block, available, services.opts.dpi)
        if cols then
          lines, failure = services.kitty:place(pic, cols, rows)
          if lines then
            -- Never mutate the image chunks shared with other windows.
            lines, used = vim.deepcopy(lines), cols
          end
        else
          failure = "窗口或表格空间不足"
        end
      end
      if not lines and not failure then
        pending = true
      end
    end
    local kind = "source"
    if lines then
      kind = "image"
    elseif item.text then
      used = fn.strdisplaywidth(item.text)
      if not item.in_table or show_source or used <= original then
        kind = "unicode"
        lines = { { { item.text, "Special" } } }
      else
        failure = "表格空间不足"
      end
    else
      failure = "有公式超出安全语法或长度限制"
    end
    reason = reason or failure
    counts[kind] = counts[kind] + 1

    if not lines or (show_source and item.block) then
      -- Override lower-priority Markdown escape conceal on unsupported
      -- formulas and on all source lines of the block under the cursor.
      push(plan, item.row, item.col, { end_row = item.end_row, end_col = item.end_col, conceal = false })
    end
    if lines then
      if show_source then
        local target = current and cursor or item.end_row
        if preview_row ~= target then
          preview, preview_row = {}, target
          preview_opts = { virt_lines = preview, virt_lines_overflow = "wrap" }
          push(plan, target, 0, preview_opts)
        end
        vim.list_extend(preview, prefix(lines, 2))
        if current and cursor > top and fn.winline() + #preview > info.height then
          preview_opts.virt_lines_above = true
        end
      else
        if item.in_table and original > used then
          table.insert(lines[1], pad(original - used))
        end
        replace(plan, item, lines, item.block and indent or 0)
      end
    end
    byte = item.end_col
    column = indent + (lines and not show_source and not item.in_table and used or original)
  end
  return plan, counts, reason, pending
end

function View:update(state, services)
  local plan, counts, reason, pending
  api.nvim_win_call(self.win, function()
    plan, counts, reason, pending = build(self, state, services)
  end)
  if self.tick ~= state.tick or not vim.deep_equal(plan, self.plan) then
    api.nvim_buf_clear_namespace(self.buf, self.ns, 0, -1)
    for _, mark in ipairs(plan) do
      api.nvim_buf_set_extmark(self.buf, self.ns, mark[1], mark[2], mark[3])
    end
    self.tick, self.plan = state.tick, plan
    -- Inline conceal and virtual lines can themselves change the visible
    -- bottom line. Recheck after Nvim has recomputed the window layout.
    services:request()
  end
  self.counts, self.reason, self.pending = counts, reason, pending
end

return View
