local convert = require("markdown_math.math").convert

local cases = {
  { [[x^2 + y^2 = z^2]], "x² + y² = z²" },
  { [[\alpha_i^2 \leq \beta]], "αᵢ² ≤ β" },
  { [[\sqrt{x+1}]], "√(x+1)" },
  { [[E=mc^2]], "E = mc²" },
  { [[\sum_{i=1}^{n} i = \frac{n(n+1)}{2}]], "∑ᵢ₌₁ⁿ i = (n(n+1))/2" },
  { [[\int_0^1 x^2 \, dx = \frac{1}{3}]], "∫₀¹ x² dx = 1/3" },
  { [[x_1]], "x₁" },
  { [[N \bmod 4]], "N mod 4" },
  { [[\deg(P^2) \le 2k]], "deg(P²) ≤ 2k" },
  { [[\blacksquare]], "■" },
  { [[\frac{a+b}{c}]], "(a+b)/c" },
  { [[x/\frac{a}{b}]], "x/(a/b)" },
  { [[\frac{1}{a+b}x]], "(1/(a+b))x" },
  { [[{a+b}c]], "(a+b)c" },
  { [[\frac{{a+b}}{\frac{c}{d}}]], "(a+b)/(c/d)" },
  { [[x^{2q}_{ijq}]], "x^(2q)_(ijq)" },
  { [[{a+b}^2]], "(a+b)²" },
  { [[f''(x) \mapsto \mathbb{R}]], "f′′(x) ↦ ℝ" },
  { [[\left(\frac{1}{\sqrt[3]{x}}\right)]], "(1/∛(x))" },
  { [=[\sqrt[\left[a\right]]{x}]=], "^([a])√(x)" },
  { [[\left\{x \in \mathbb{Z}\right\}]], "{x ∈ ℤ}" },
  { [[\sin(x) + \cos x]], "sin(x) + cos x" },
  { [[a \Rightarrow b \subseteq c]], "a ⇒ b ⊆ c" },
  { [[\text{for } x \ne 0]], "for x ≠ 0" },
  { [[\{\%\}]], "{%}" },
  { [[x^{n^2}]], "x^(n²)" },
  { "x\n\t + y", "x + y" },
}

for _, case in ipairs(cases) do
  local source, expected = case[1], case[2]
  local unicode, tex = convert(source)
  assert(unicode == expected, ("bad Unicode for %q: got %q, expected %q"):format(
    source, tostring(unicode), tostring(expected)))
  assert(type(tex) == "string" and #tex > 0, "missing generated TeX")
  local _, validated = convert(tex)
  assert(validated == tex, ("TeX reconstruction is not stable for %q"):format(source))
  assert(not tex:find("^^", 1, true), "raw TeX character encoding")
end

local rejected = {
  "", " \t\r\n ", "{}", [[\quad\!]], [[\text{  }]],
  [[\unknown{a}]], [[x^{\unknown{a}}]], [[\mathrm{a + b}]],
  [[\frac{a}]], [[\frac a b]], [[\frac{a}{b]], [[\sqrt{a}}]],
  [[\sqrt[2{x}]], [[\left(x]], [[x\right)]], [[\left\text{x}\right.]],
  [[x_{}]], [[x^]], [[^x]], [[x^2^3]], [[x_a_b]], [[x'^2]],
  [[x^^2]], [[^^5cinput{probe}]], [[\text{carets^^}]], [[x^{^2}]],
  [[\input{probe}]], [[\openin1=probe]], [[\openout1=probe]], [[\write18{test}]],
  [[\newcommand{\x}{a}]], [[\csname input\endcsname]], [[\catcode]],
  [[\usepackage{example}]], [[\end{document}]], [[\def\foo{x}]],
  [[\text{\input{probe}}]], [[\text{a%b}]], [[\text{a#b}]],
  [[\text{a~b}]], [[\text{a$b}]], [[\text{a&b}]], [[x% comment]], [[\{%]],
  "x#1", "x&y", "x~y", "x$y",
  "x\\", "x\0", "x\27", "x\255", "x中文",
  string.rep("{", 13) .. "x" .. string.rep("}", 13),
  string.rep("x", 2049),
}
for _, source in ipairs(rejected) do
  local unicode, tex = convert(source)
  assert(unicode == nil and tex == nil, ("unsafe or invalid formula accepted: %q"):format(source))
end

for _, value in ipairs({ true, 10, {} }) do
  local unicode, tex = convert(value)
  assert(unicode == nil and tex == nil, "non-string accepted")
end

print("math conversion and safe TeX reconstruction passed")
