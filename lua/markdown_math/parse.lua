local M = {}

local max_body = 4096
local max_block_lines = 64
local excluded_inline = {
  code_span = true,
  html_tag = true,
  image = true,
  email_autolink = true,
  uri_autolink = true,
  link_destination = true,
  link_label = true,
  link_title = true,
}

local function escaped(text, index)
  local start = index
  while start > 1 and text:sub(start - 1, start - 1) == "\\" do
    start = start - 1
  end
  return (index - start) % 2 == 1
end

local function text_region(node, lines, in_table)
  local row, col, end_row, end_col = node:range()
  local starts = { [row] = col }
  for i = 0, node:named_child_count() - 1 do
    local child = node:named_child(i)
    if child:type() == "block_continuation" then
      local _, _, continuation_row, continuation_col = child:range()
      starts[continuation_row] = math.max(starts[continuation_row] or 0, continuation_col)
    end
  end

  local slices = {}
  for r = row, math.min(end_row, #lines - 1) do
    local start = starts[r] or 0
    local finish = r == end_row and end_col or #lines[r + 1]
    if finish > start or r < end_row then
      slices[#slices + 1] = { row = r, col = start, text = lines[r + 1]:sub(start + 1, finish), masks = {} }
    end
  end
  return { row = row, col = col, end_row = end_row, end_col = end_col, in_table = in_table, slices = slices }
end

local function key(row, col, end_row, end_col)
  return table.concat({ row, col, end_row, end_col }, ",")
end

local function tree_regions(buf, lines, first, last)
  local parser = vim.treesitter.get_parser(buf, "markdown")
  local trees = parser and parser:parse(first and { first, last + 1 } or true)
  if not trees or #trees == 0 then
    return nil
  end

  local regions = {}
  local function visit(node)
    local kind = node:type()
    if kind == "inline" or kind == "pipe_table_cell" then
      regions[#regions + 1] = text_region(node, lines, kind == "pipe_table_cell")
    elseif kind ~= "ERROR" and kind ~= "fenced_code_block" and kind ~= "indented_code_block"
      and kind ~= "html_block" and kind ~= "link_reference_definition"
    then
      local start, count = 0, node:named_child_count()
      if first then
        local stop = count
        while start < stop do
          local mid = math.floor((start + stop) / 2)
          local _, _, end_row = node:named_child(mid):range()
          if end_row < first then start = mid + 1 else stop = mid end
        end
      end
      for i = start, count - 1 do
        local child = node:named_child(i)
        if last and child:start() > last then break end
        visit(child)
      end
    end
  end
  for _, tree in ipairs(trees) do
    visit(tree:root())
  end

  local inline = {}
  parser:for_each_tree(function(tree, language)
    if language:lang() == "markdown_inline" then
      local root = tree:root()
      inline[key(root:range())] = root
    end
  end)
  return regions, inline
end

local function fallback_regions(lines, metadata)
  local regions, paragraph = {}, {}
  local fence_char, fence_length
  local function flush()
    if #paragraph > 0 then
      regions[#regions + 1] = { in_table = false, slices = paragraph, fallback = true }
    end
    paragraph = {}
  end

  for i = metadata + 1, #lines do
    local line = lines[i]
    local run = line:match("^ ? ? ?(`+)") or line:match("^ ? ? ?(~+)")
    if run and #run >= 3 then
      local character = run:sub(1, 1)
      if not fence_char then
        fence_char, fence_length = character, #run
      elseif character == fence_char and #run >= fence_length and line:match("^[ `~]*%s*$") then
        fence_char, fence_length = nil, nil
      end
      flush()
    elseif line:match("^%s*$") then
      flush()
    elseif not fence_char then
      local trimmed = line:match("^%s*(.*)")
      if trimmed:match("^</?%a[%w-]*[ >/]")
        or (trimmed:match("^<[!?]") and not trimmed:match("^<!%-%-"))
      then
        -- Without the block grammar, a raw HTML block can span later paragraphs.
        break
      end
      paragraph[#paragraph + 1] = { row = i - 1, col = 0, text = line, masks = {} }
    end
  end
  flush()
  return regions, {}
end

local function metadata_end(lines)
  local line = (lines[1] or ""):gsub("^\239\187\191", "")
  local first = line:sub(1, 3)
  if (first ~= "---" and first ~= "+++") or not line:match("^...%s*$") then
    return 0
  end
  for row = 2, #lines do
    local start = lines[row]:sub(1, 3)
    if (start == first or (first == "---" and start == "...")) and lines[row]:match("^...%s*$") then
      return row
    end
  end
  if first == "---" and (lines[2] or ""):match("^%s*$") then
    return 0
  end
  return #lines
end

local function mark(slices, row, col, end_row, end_col, logical)
  local origin = logical and 0 or slices[1].row
  for r = math.max(row, origin), math.min(end_row, origin + #slices - 1) do
    local slice = slices[r - origin + 1]
    local offset = logical and 0 or slice.col
    local first = r == row and math.max(1, col - offset + 1) or 1
    local after = r == end_row and math.min(#slice.text + 1, end_col - offset + 1) or #slice.text + 1
    if after > first then
      slice.masks[#slice.masks + 1] = { first, after }
    end
  end
end

local function inline_masks(slices, root, buf, logical)
  local ambiguous = false
  local function visit(node)
    local kind = node:type()
    if excluded_inline[kind] then
      local row, col, end_row, end_col = node:range()
      mark(slices, row, col, end_row, end_col, logical)
    elseif kind == "latex_block" and not logical then
      if not ambiguous then
        local value = vim.treesitter.get_node_text(node, buf)
        ambiguous = value:find("[`%[]") ~= nil or value:find("<!--", 1, true) ~= nil
      end
    else
      for i = 0, node:named_child_count() - 1 do
        visit(node:named_child(i))
      end
    end
  end
  visit(root)
  return ambiguous
end

local function conservative_inline(slices)
  for _, slice in ipairs(slices) do
    local line = slice.text
    local protected = line:gsub("\\[%[%]]", "")
    if line:find("[`<|]") or protected:find("[%[%]]") or line:match("^[>%-+*#]")
      or line:match("^%d+[.)]%s") or line:match("^%s")
    then
      return false
    end
  end
  return true
end

local function prepare(region, inline, buf)
  local slices = region.slices
  if #slices == 0 then
    return false
  end
  if region.fallback then
    return conservative_inline(slices)
  end

  local root = inline[key(region.row, region.col, region.end_row, region.end_col)]
  if root and not inline_masks(slices, root, buf, false) then
    return true
  end

  local content = {}
  for i, slice in ipairs(slices) do
    content[i] = (slice.text:gsub("%$", "="))
    slice.masks = {}
  end
  -- A dollar span can hide a code span, link or comment from the inline grammar.
  -- Reparse with neutral bytes so Markdown exclusions keep their source columns.
  local ok, trees = pcall(function()
    local parser = vim.treesitter.get_string_parser(table.concat(content, "\n"), "markdown_inline")
    return parser and parser:parse(true)
  end)
  if ok and trees and trees[1] then
    inline_masks(slices, trees[1]:root(), buf, true)
    return true
  end
  return conservative_inline(slices)
end

local function compare_masks(a, b)
  return a[1] < b[1]
end

local function hide_comments(regions, lines)
  local comment_end
  for _, region in ipairs(regions) do
    for _, slice in ipairs(region.slices) do
      local text, pos = slice.text, 1
      local mask_index, mask_end = 1, 0
      table.sort(slice.masks, compare_masks)
      local mask_count = #slice.masks
      while pos <= #text do
        if comment_end then
          if slice.row > comment_end.row then
            comment_end = nil
          else
            local after = slice.row == comment_end.row and comment_end.col - slice.col + 1 or #text + 1
            if after > pos then
              slice.masks[#slice.masks + 1] = { pos, math.min(after, #text + 1) }
              pos = after
            end
            if slice.row == comment_end.row then
              comment_end = nil
            end
          end
        else
          local start = text:find("<!--", pos, true)
          if not start then
            break
          end
          pos = start + 4
          while mask_index <= mask_count and slice.masks[mask_index][1] <= start do
            mask_end = math.max(mask_end, slice.masks[mask_index][2])
            mask_index = mask_index + 1
          end
          if start >= mask_end and not escaped(text, start) then
            pos = start
            comment_end = { row = #lines, col = 0 }
            for i = slice.row + 1, #lines do
              local _, finish = lines[i]:find("-->", i == slice.row + 1 and slice.col + start + 4 or 1, true)
              if finish then
                comment_end = { row = i - 1, col = finish }
                break
              end
            end
          end
        end
      end
    end
  end
end

local function append(result, slice, start, last_slice, finish, body, block, in_table)
  if #body > max_body then
    return
  end
  body = vim.trim(body)
  if body ~= "" then
    result[#result + 1] = {
      row = slice.row,
      col = slice.col + start - 1,
      end_row = last_slice.row,
      end_col = last_slice.col + finish - 1,
      body = body,
      block = block,
      in_table = in_table,
    }
  end
end

local function mark_urls(slice)
  local pos = 1
  while true do
    local first, last = slice.text:find("://", pos, true)
    if not first then
      break
    end
    pos = slice.text:find("[%s<>\"']", last + 1) or #slice.text + 1
    slice.masks[#slice.masks + 1] = { first, pos }
  end
end

local function block_end(text, first, ending, delimiter)
  if ending - first < 1 or text:sub(ending - 1, ending) ~= delimiter then
    return false
  end
  if delimiter == "$$" and text:sub(ending - 2, ending - 2) == "$" then
    return false
  end
  return not escaped(text, ending - 1)
end

local function blocks(region, result)
  local pending, hidden = nil, {}
  if region.in_table then
    return hidden
  end
  for i, slice in ipairs(region.slices) do
    local text = slice.text
    local first, ending = text:find("%S"), text:match("^.*()%S")
    if #slice.masks > 0 or not first then
      pending = nil
    else
      local opening = text:sub(first, first + 1)
      if pending then
        local finish = block_end(text, first, ending, pending.close)
        local part_end = finish and ending - 2 or #text
        pending.bytes = pending.bytes + part_end + 1
        if pending.bytes > max_body or i - pending.index >= max_block_lines then
          pending = nil
        else
          pending.parts[#pending.parts + 1] = text:sub(1, part_end)
          if finish then
            local before = #result
            append(result, pending.slice, pending.first, slice, ending + 1, table.concat(pending.parts, "\n"), true, false)
            if #result > before then
              for index = pending.index, i do
                hidden[index] = true
              end
            end
            pending, opening = nil, nil
          end
        end
      end

      if not pending and (opening == "\\[" or (opening == "$$" and text:sub(first + 2, first + 2) ~= "$")) then
        local close = opening == "$$" and "$$" or "\\]"
        if ending >= first + 3 and block_end(text, first + 2, ending, close) then
          local body = text:sub(first + 2, ending - 2)
          if not body:find(close, 1, true) then
            local before = #result
            append(result, slice, first, slice, ending + 1, body, true, false)
            hidden[i] = #result > before
          end
        elseif #text - first < max_body and not text:find(close, first + 2, true) then
          local part = text:sub(first + 2)
          pending = { slice = slice, first = first, index = i, close = close, parts = { part }, bytes = #part }
        end
      end
    end
  end
  return hidden
end

local function scan_inline(result, slice, start, after, in_table)
  if start >= after then
    return
  end
  local text, pending, pos = slice.text:sub(start, after - 1), nil, 1
  while pos <= #text do
    local first = text:find("[\\${}]", pos)
    if not first then
      break
    end
    local char, next_char = text:sub(first, first), text:sub(first + 1, first + 1)
    local token
    if char == "\\" then
      pos = first + (first < #text and 2 or 1)
      if pos == first + 2 and (next_char == "(" or next_char == ")") then
        token = next_char
      end
    elseif char == "$" then
      pos = first + 1
      while text:sub(pos, pos) == "$" do
        pos = pos + 1
      end
      if pos == first + 1 then
        token = "$"
      elseif not pending or pending.depth == 0 then
        pending = nil
      end
    else
      pos = first + 1
      if pending then
        pending.depth = math.max(0, pending.depth + (char == "{" and 1 or -1))
      end
    end

    if token and (not pending or pending.depth == 0 or token == pending.close) then
      local money = false
      if pending and token == "$" and first - pending.after <= max_body
        and text:sub(pending.after, pending.after):match("%d") then
        local amount = text:sub(pending.after, first - 1)
        local punctuation = amount:match("^%d[%d.,]*(...)")
        money = punctuation == "，" or punctuation == "。" or punctuation == "；"
          or punctuation == "、" or punctuation == "：" or amount:match("^%d[%d.,]*,$") ~= nil
      end
      if pending and token == pending.close
        and (token ~= "$" or (not money and not text:sub(first - 1, first - 1):match("%s") and not next_char:match("%d")))
      then
        if first - pending.after <= max_body then
          append(result, slice, start + pending.first - 1, slice, start + pos - 1,
            text:sub(pending.after, first - 1), false, in_table)
        end
        pending = nil
      elseif token == "(" or (token == "$" and pos <= #text and not next_char:match("%s")) then
        pending = { first = first, after = pos, close = token == "(" and ")" or "$", depth = 0 }
      else
        pending = nil
      end
    end
  end
end

function M.scan(buf, first, last)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local candidate = false
  for _, line in ipairs(lines) do
    if first and line:find("<!--", 1, true) then
      -- An inline HTML comment can continue across Markdown paragraphs.
      -- Include the earlier syntax to distinguish comment openers in code.
      first, last = nil, nil
    end
    candidate = candidate or line:find("$", 1, true) or line:find("\\(", 1, true) or line:find("\\[", 1, true)
    if candidate and not first then break end
  end
  if not candidate then
    return {}
  end

  local metadata = metadata_end(lines)
  local ok, regions, inline = pcall(tree_regions, buf, lines, first, last)
  if not ok or not regions then
    regions, inline = fallback_regions(lines, metadata)
  end
  local after_metadata, prepared = {}, {}
  for _, region in ipairs(regions) do
    if region.slices[1] and region.slices[1].row >= metadata then
      after_metadata[#after_metadata + 1] = region
      if prepare(region, inline, buf) then
        for _, slice in ipairs(region.slices) do
          mark_urls(slice)
        end
        prepared[#prepared + 1] = region
      end
    end
  end
  hide_comments(after_metadata, lines)

  local result = {}
  for _, region in ipairs(prepared) do
    local hidden = blocks(region, result)
    for i, slice in ipairs(region.slices) do
      if not hidden[i] and not slice.text:match("^%s*%[[^%]]+%]:") then
        table.sort(slice.masks, compare_masks)
        local pos = 1
        for _, mask in ipairs(slice.masks) do
          if mask[1] > pos then
            scan_inline(result, slice, pos, mask[1], region.in_table)
          end
          pos = math.max(pos, mask[2])
        end
        scan_inline(result, slice, pos, #slice.text + 1, region.in_table)
      end
    end
  end

  table.sort(result, function(a, b)
    return a.row < b.row or (a.row == b.row and a.col < b.col)
  end)
  return result
end

return M
