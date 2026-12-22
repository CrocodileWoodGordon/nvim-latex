local parse = require("markdown_math.parse")
local eq = function(expected, actual)
  assert(vim.deep_equal(expected, actual), ("expected %s\nreceived %s"):format(vim.inspect(expected), vim.inspect(actual)))
end

local buf = vim.api.nvim_create_buf(false, true)
local function scan(lines)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  return parse.scan(buf)
end

local function formulas(results)
  return vim.tbl_map(function(item) return item.body end, results)
end

local fixture = vim.fn.readfile("tests/fixtures/math.md")
local result = scan(fixture)
eq({
  [[x^2 + y^2 = z^2]], [[\alpha_i^2 \leq \beta]], [[\sqrt{x+1}]], [[E=mc^2]],
  [[\sum_{i=1}^{n} i = \frac{n(n+1)}{2}]], [[\int_0^1 x^2 \, dx = \frac{1}{3}]], "x_1",
}, formulas(result))
eq({ 2, 19, 2, 36 }, { result[1].row, result[1].col, result[1].end_row, result[1].end_col })
eq({ 7, 0, 9, 2 }, { result[5].row, result[5].col, result[5].end_row, result[5].end_col })
eq({ false, false, false, true, true, true, false }, vim.tbl_map(function(item) return item.block end, result))
eq({ false, false, false, false, false, false, true }, vim.tbl_map(function(item) return item.in_table end, result))
for _, item in ipairs(result) do
  local source = vim.api.nvim_buf_get_text(buf, item.row, item.col, item.end_row, item.end_col, {})
  assert(source[1]:match("^[\\$]"))
  assert(source[#source]:match("[%)%]$]$"))
end

eq({ "y", "z", "p", "d", "3.14" }, formulas(scan({
  [[中文 \$x\$ 后 \\$y$，\\(x\\) \\\(z\)，\(\) $ $]],
  [[$5 和 $10，$5，$p$，$5 and $8, $d$ 和 $3.14$。]],
  [=[inline $$only_block$$ and \[block_only\]]=],
  "$unclosed",
  "",
  "end$",
})))

local grouped = scan({
  [[   $$\frac{{a+b}}{c}$$  ]],
  "",
  "- $$",
  "  x + 1",
  "  $$",
  "",
  "> \\[",
  "> a^2",
  "> b^2",
  "> \\]",
  "",
  "    $indented_code$",
  "",
  "\t$tab_indented_code$",
  "",
  "$$",
  "broken paragraph",
  "",
  "another paragraph",
  "$$",
  "",
  "after. $ok$",
})
eq({ [[\frac{{a+b}}{c}]], "x + 1", "a^2\nb^2", "ok" }, formulas(grouped))
eq({ 2, 4 }, { grouped[3].col, grouped[3].end_col })
eq({ 6, 9 }, { grouped[3].row, grouped[3].end_row })

eq({ "label", "good", "after", "second", "last" }, formulas(scan({
  "+++",
  "description = '$front_matter$'",
  "+++",
  "",
  "````markdown",
  "```latex",
  "$nested_fence$",
  "```",
  "````",
  "",
  "~~~latex",
  "$tilde_fence$",
  "~~~",
  "",
  "[link $label$](https://example.org/$url$ 'title $title$') $good$",
  "[reference]: https://example.org/$reference$",
  "https://example.org/$bare$ <https://example.org/$autolink$> $after$",
  "",
  "ordinary ``code",
  "$code$ ` still code`` and $second$",
  "",
  "$invalid `$code$` invalid$ <!-- $comment$ -->",
  "text <!--",
  "$comment$",
  "",
  "$comment$",
  "closing --> $last$",
})))

eq({ "good" }, formulas(scan({
  string.rep("长", 25000) .. " $" .. string.rep("x", 30000) .. "$ and $good$",
  "$$",
  string.rep("x", 1500),
  string.rep("x", 1500),
  string.rep("x", 1500),
  "$$",
})))

eq({ [[\input{a}]], [[\sqrt{x]] }, formulas(scan({ [[ $\input{a}$ before \(\sqrt{x\)]] })))
eq({ [[\text{\(raw\)}]], [[\text{$raw$}]], "ok" }, formulas(scan({
  [[$\text{\(raw\)}$ and \(\text{$raw$}\) and $ok$]],
})))
eq({ "x<y>z" }, formulas(scan({ "Ordinary relations $x<y>z$." })))
eq({ "rule" }, formulas(scan({ "---", "", "$rule$" })))
eq({}, formulas(scan({ "No mathematical delimiters." })))
eq({ "edited" }, formulas(scan({ "$edited$" })))
eq({ "edited_again" }, formulas(scan({ "$edited_again$" })))

local get_parser = vim.treesitter.get_parser
vim.treesitter.get_parser = function() return nil end
local fallback = scan({
  "---",
  "description: '$front_matter$'",
  "---",
  "$plain$",
  "",
  "```latex",
  "$fence$",
  "```",
  "",
  "    $indented_code$",
  "",
  "normal `$code$` and $uncertain$",
  "",
  "text <!--",
  "$comment$",
  "",
  "$comment$",
  "closing -->",
  "",
  "\\[",
  "q",
  "\\]",
  "",
  "<pre>",
  "",
  "$raw_html$",
})
vim.treesitter.get_parser = get_parser
eq({ "plain", "q" }, formulas(fallback))
print("markdown_math parse tests passed")
