local M = {}

local symbols = {
  alpha = "α", beta = "β", gamma = "γ", delta = "δ", epsilon = "ϵ",
  varepsilon = "ε", zeta = "ζ", eta = "η", theta = "θ", vartheta = "ϑ",
  iota = "ι", kappa = "κ", varkappa = "ϰ", lambda = "λ", mu = "μ", nu = "ν",
  xi = "ξ", pi = "π", varpi = "ϖ", rho = "ρ", varrho = "ϱ", sigma = "σ",
  varsigma = "ς", tau = "τ", upsilon = "υ", phi = "ϕ", varphi = "φ",
  chi = "χ", psi = "ψ", omega = "ω",
  Gamma = "Γ", Delta = "Δ", Theta = "Θ", Lambda = "Λ", Xi = "Ξ",
  Pi = "Π", Sigma = "Σ", Upsilon = "Υ", Phi = "Φ", Psi = "Ψ", Omega = "Ω",
  infty = "∞", partial = "∂", nabla = "∇", emptyset = "∅", varnothing = "∅",
  forall = "∀", exists = "∃", nexists = "∄", neg = "¬", lnot = "¬", aleph = "ℵ",
  hbar = "ℏ", ell = "ℓ", prime = "′", angle = "∠", triangle = "△",
  Re = "ℜ", Im = "ℑ", perp = "⊥", top = "⊤", bot = "⊥",
  dots = "…", ldots = "…", cdots = "⋯", vdots = "⋮", ddots = "⋱", blacksquare = "■",
}

local operators = {
  pm = "±", mp = "∓", times = "×", cdot = "⋅", div = "÷", ast = "∗",
  circ = "∘", bullet = "∙", star = "⋆", oplus = "⊕", otimes = "⊗",
  cup = "∪", cap = "∩", setminus = "∖", land = "∧", wedge = "∧",
  lor = "∨", vee = "∨", bmod = "mod",
}

local relations = {
  le = "≤", leq = "≤", ge = "≥", geq = "≥", ne = "≠", neq = "≠",
  ll = "≪", gg = "≫", approx = "≈", sim = "∼", simeq = "≃", cong = "≅",
  equiv = "≡", propto = "∝", ["in"] = "∈", notin = "∉", ni = "∋",
  subset = "⊂", supset = "⊃", subseteq = "⊆", supseteq = "⊇",
  nsubseteq = "⊈", nsupseteq = "⊉", mid = "∣", nmid = "∤",
  parallel = "∥", nparallel = "∦", models = "⊨", vdash = "⊢",
  to = "→", gets = "←", rightarrow = "→", leftarrow = "←",
  leftrightarrow = "↔", Rightarrow = "⇒", Leftarrow = "⇐", Leftrightarrow = "⇔",
  longrightarrow = "⟶", longleftarrow = "⟵", longleftrightarrow = "⟷",
  Longrightarrow = "⟹", Longleftarrow = "⟸", Longleftrightarrow = "⟺",
  mapsto = "↦", longmapsto = "⟼", implies = "⇒", impliedby = "⇐", iff = "⇔",
  uparrow = "↑", downarrow = "↓", updownarrow = "↕",
}

local functions = {
  sin = true, cos = true, tan = true, cot = true, sec = true, csc = true,
  arcsin = true, arccos = true, arctan = true, sinh = true, cosh = true, tanh = true,
  exp = true, log = true, ln = true, lim = true, limsup = "lim sup", liminf = "lim inf",
  sup = true, inf = true, min = true, max = true, gcd = true, det = true, deg = true,
  sum = "∑", prod = "∏", coprod = "∐", int = "∫", iint = "∬",
  iiint = "∭", oint = "∮", bigcup = "⋃", bigcap = "⋂", bigoplus = "⨁",
}

local spacing = {
  [","] = " ", [":"] = " ", [";"] = " ", ["!"] = "", [" "] = " ",
  quad = " ", qquad = " ", enspace = " ", thinspace = " ",
}

local escape_symbols = {
  ["$"] = "$", ["%"] = "%", ["#"] = "#", ["&"] = "&", ["_"] = "_",
  ["{"] = "{", ["}"] = "}", vert = "|", Vert = "‖", ["|"] = "‖",
  lvert = "|", rvert = "|", lVert = "‖", rVert = "‖",
  langle = "⟨", rangle = "⟩", lfloor = "⌊", rfloor = "⌋",
  lceil = "⌈", rceil = "⌉", lbrace = "{", rbrace = "}",
  lbrack = "[", rbrack = "]", backslash = "∖",
}

local open_delimiters = {
  ["{"] = true, langle = true, lfloor = true, lceil = true,
  lbrace = true, lbrack = true, lvert = true, lVert = true,
}
local close_delimiters = {
  ["}"] = true, rangle = true, rfloor = true, rceil = true,
  rbrace = true, rbrack = true, rvert = true, rVert = true,
}
local sized_delimiters = {
  ["("] = "(", [")"] = ")", ["["] = "[", ["]"] = "]",
  ["|"] = "|", ["/"] = "/", ["."] = "",
  ["\\{"] = "{", ["\\}"] = "}", ["\\|"] = "‖",
  ["\\langle"] = "⟨", ["\\rangle"] = "⟩", ["\\lfloor"] = "⌊", ["\\rfloor"] = "⌋",
  ["\\lceil"] = "⌈", ["\\rceil"] = "⌉", ["\\lbrace"] = "{", ["\\rbrace"] = "}",
  ["\\lbrack"] = "[", ["\\rbrack"] = "]", ["\\vert"] = "|", ["\\Vert"] = "‖",
  ["\\lvert"] = "|", ["\\rvert"] = "|", ["\\lVert"] = "‖", ["\\rVert"] = "‖",
  ["\\uparrow"] = "↑", ["\\downarrow"] = "↓", ["\\updownarrow"] = "↕",
  ["\\backslash"] = "∖",
}

local superscript = {
  ["0"] = "⁰", ["1"] = "¹", ["2"] = "²", ["3"] = "³", ["4"] = "⁴", ["5"] = "⁵",
  ["6"] = "⁶", ["7"] = "⁷", ["8"] = "⁸", ["9"] = "⁹",
  ["+"] = "⁺", ["−"] = "⁻", ["="] = "⁼", ["("] = "⁽", [")"] = "⁾",
  a = "ᵃ", b = "ᵇ", c = "ᶜ", d = "ᵈ", e = "ᵉ", f = "ᶠ", g = "ᵍ",
  h = "ʰ", i = "ⁱ", j = "ʲ", k = "ᵏ", l = "ˡ", m = "ᵐ", n = "ⁿ",
  o = "ᵒ", p = "ᵖ", r = "ʳ", s = "ˢ", t = "ᵗ", u = "ᵘ", v = "ᵛ",
  w = "ʷ", x = "ˣ", y = "ʸ", z = "ᶻ", ["α"] = "ᵅ", ["β"] = "ᵝ",
  ["γ"] = "ᵞ", ["δ"] = "ᵟ", ["θ"] = "ᶿ", ["φ"] = "ᵠ", ["χ"] = "ᵡ",
}
local subscript = {
  ["0"] = "₀", ["1"] = "₁", ["2"] = "₂", ["3"] = "₃", ["4"] = "₄", ["5"] = "₅",
  ["6"] = "₆", ["7"] = "₇", ["8"] = "₈", ["9"] = "₉",
  ["+"] = "₊", ["−"] = "₋", ["="] = "₌", ["("] = "₍", [")"] = "₎",
  a = "ₐ", e = "ₑ", h = "ₕ", i = "ᵢ", j = "ⱼ", k = "ₖ", l = "ₗ",
  m = "ₘ", n = "ₙ", o = "ₒ", p = "ₚ", r = "ᵣ", s = "ₛ", t = "ₜ",
  u = "ᵤ", v = "ᵥ", x = "ₓ", ["β"] = "ᵦ", ["γ"] = "ᵧ", ["ρ"] = "ᵨ", ["φ"] = "ᵩ", ["χ"] = "ᵪ",
}

local blackboard = {
  A = "𝔸", B = "𝔹", C = "ℂ", D = "𝔻", E = "𝔼", F = "𝔽", G = "𝔾", H = "ℍ",
  I = "𝕀", J = "𝕁", K = "𝕂", L = "𝕃", M = "𝕄", N = "ℕ", O = "𝕆", P = "ℙ",
  Q = "ℚ", R = "ℝ", S = "𝕊", T = "𝕋", U = "𝕌", V = "𝕍", W = "𝕎", X = "𝕏",
  Y = "𝕐", Z = "ℤ",
}

local function trim(str)
  return str:match("^ *(.-) *$")
end

local function small_script(str, marker)
  local glyphs = marker == "^" and superscript or subscript
  local rendered = {}
  for char in str:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    if char ~= " " then
      if not glyphs[char] then
        return marker .. "(" .. str .. ")"
      end
      rendered[#rendered + 1] = glyphs[char]
    end
  end
  return table.concat(rendered)
end

local function item(unicode, tex, kind, simple)
  return { unicode = unicode, tex = tex, kind = kind, simple = simple ~= false }
end

local function grouped(node)
  return node.simple and node.unicode or "(" .. node.unicode .. ")"
end

local close_kind = { [")"] = true, ["]"] = true }
local open_kind = { ["("] = true, ["["] = true }
local punctuation = { [","] = true, [";"] = true }
local ascii_relations = { [":"] = true, ["<"] = true, ["="] = true, [">"] = true }
local ascii_operators = { ["+"] = "+", ["-"] = "−", ["*"] = "∗" }
local ascii_atoms = { ["!"] = true, ["."] = true, ["/"] = true, ["|"] = true, ["?"] = true }

local Parser = {}
Parser.__index = Parser

function Parser:peek()
  return self.body:sub(self.pos, self.pos)
end

function Parser:skip_space()
  local _, last = self.body:find("^[ \t\r\n]*", self.pos)
  self.pos = last + 1
end

function Parser:command()
  local name = self.body:match("^\\([A-Za-z]+)", self.pos)
    or self.body:match("^\\([^\r\n])", self.pos)
  self.pos = self.pos + (name and #name + 1 or 1)
  return name
end

function Parser:delimiter()
  self:skip_space()
  local delimiter = self:peek()
  if delimiter == "\\" then
    local name = self:command()
    delimiter = name and "\\" .. name or ""
  else
    self.pos = self.pos + 1
  end
  if sized_delimiters[delimiter] then
    return sized_delimiters[delimiter], delimiter .. " "
  end
end

function Parser:argument(depth)
  self:skip_space()
  if self:peek() == "{" then
    self.pos = self.pos + 1
    return self:sequence(depth + 1, "}")
  end
end

function Parser:plain_argument(pattern)
  self:skip_space()
  local value = self.body:match(pattern, self.pos)
  if value then
    self.pos = self.pos + #value + 2
  end
  return value
end

function Parser:macro(name, depth)
  if not name then
    return
  end
  local tex = "\\" .. name .. (name:match("^[A-Za-z]") and " " or "")
  if symbols[name] then
    return item(symbols[name], tex)
  elseif operators[name] then
    return item(operators[name], tex, "operator")
  elseif relations[name] then
    return item(relations[name], tex, "relation")
  elseif functions[name] then
    return item(functions[name] == true and name or functions[name], tex, "function")
  elseif spacing[name] then
    return item(spacing[name], tex, "spacing")
  elseif escape_symbols[name] then
    local kind = open_delimiters[name] and "open" or close_delimiters[name] and "close"
    return item(escape_symbols[name], tex, kind)
  elseif name == "frac" or name == "dfrac" or name == "tfrac" then
    local numerator = self:argument(depth)
    local denominator = numerator and self:argument(depth)
    if denominator then
      return item(grouped(numerator) .. "/" .. grouped(denominator),
        tex .. "{" .. numerator.tex .. "}{" .. denominator.tex .. "}", "fraction", false)
    end
  elseif name == "sqrt" then
    self:skip_space()
    local index
    if self:peek() == "[" then
      self.pos = self.pos + 1
      index = self:sequence(depth + 1, "]")
      if not index then
        return
      end
    end
    local radicand = self:argument(depth)
    if radicand then
      local radical = "√"
      if index then
        local roots = { ["3"] = "∛", ["4"] = "∜" }
        radical = roots[index.unicode] or small_script(index.unicode, "^") .. radical
        tex = tex .. "[{" .. (index.group_tex or index.tex) .. "}]"
      end
      return item(radical .. "(" .. radicand.unicode .. ")", tex .. "{" .. radicand.tex .. "}")
    end
  elseif name == "left" then
    local open, open_tex = self:delimiter()
    local inner = open and self:sequence(depth + 1, "right")
    local close, close_tex
    if inner then
      close, close_tex = self:delimiter()
    end
    if close and (open ~= "" or close ~= "") then
      return item(open .. inner.unicode .. close, tex .. open_tex .. inner.tex .. "\\right " .. close_tex,
        nil, open ~= "" and close ~= "")
    end
  elseif name == "mathbb" then
    local letters = self:plain_argument("^{([A-Z]+)}")
    if letters then
      local unicode = letters:gsub(".", blackboard)
      return item(unicode, tex .. "{" .. letters .. "}", nil, #letters == 1)
    end
  elseif name == "text" or name == "mathrm" then
    local pattern = name == "text" and "^{([ A-Za-z0-9.,;:!?()+/=-]+)}" or "^{([A-Za-z0-9]+)}"
    local value = self:plain_argument(pattern)
    if value and trim(value) ~= "" then
      local unicode = value:gsub(" +", " ")
      return item(unicode, tex .. "{" .. value .. "}", nil, #value == 1)
    end
  end
end

function Parser:atom(depth)
  local char = self:peek()
  if char == "\\" then
    return self:macro(self:command(), depth)
  elseif char == "{" then
    local group = self:argument(depth)
    if group then
      local node = item(group.unicode, "{" .. group.tex .. "}", nil, group.simple)
      node.group_tex = group.tex
      return node
    end
    return
  end

  self.pos = self.pos + 1
  if char:match("^[A-Za-z0-9]$") or ascii_atoms[char] then
    return item(char, char)
  elseif ascii_operators[char] then
    return item(ascii_operators[char], char, "operator")
  elseif ascii_relations[char] then
    return item(char, char, "relation")
  elseif open_kind[char] then
    return item(char, char, "open")
  elseif close_kind[char] then
    return item(char, char, "close")
  elseif punctuation[char] then
    return item(char, char, "punctuation")
  end
end

function Parser:scripts(base, depth)
  local unicode, tex = {}, {}
  local seen = {}

  while true do
    local before_space = self.pos
    self:skip_space()
    local marker = self:peek()
    if marker ~= "^" and marker ~= "_" and marker ~= "'" then
      self.pos = before_space
      break
    end
    local direction = marker == "'" and "^" or marker
    if seen[direction] then
      return
    end
    seen[direction] = true

    if marker == "'" then
      local primes = self.body:match("^'+", self.pos)
      self.pos = self.pos + #primes
      unicode[#unicode + 1] = string.rep("′", #primes)
      tex[#tex + 1] = primes
    else
      self.pos = self.pos + 1
      self:skip_space()
      local script
      if self:peek() == "{" then
        script = self:argument(depth)
      else
        script = self:atom(depth)
      end
      if not script or trim(script.unicode) == "" then
        return
      end
      unicode[#unicode + 1] = small_script(script.unicode, marker)
      tex[#tex + 1] = marker .. "{" .. script.tex .. "}"
    end
  end

  if #unicode == 0 then
    return base
  end
  if base.kind == "spacing" then
    return
  end
  return item(grouped(base) .. table.concat(unicode), base.tex .. table.concat(tex), base.kind)
end

local function render(nodes)
  local unicode, tex = {}, {}
  local previous, space_after = nil, false
  local significant = 0
  local simple = false

  for i, node in ipairs(nodes) do
    local kind = node.kind
    tex[#tex + 1] = node.tex
    if kind == "spacing" then
      unicode[#unicode + 1] = node.unicode
    else
      local binary = kind == "operator" and previous and previous ~= "open"
        and previous ~= "operator" and previous ~= "relation" and previous ~= "punctuation"
      local spaced = binary and (node.tex:sub(1, 1) == "\\" or node.gap or (nodes[i + 1] and nodes[i + 1].gap))
      if spaced or space_after or kind == "relation" or previous == "relation" or previous == "punctuation"
        or (previous == "function" and kind ~= "open" and kind ~= "close" and kind ~= "punctuation")
      then
        unicode[#unicode + 1] = " "
      end
      -- A horizontal fraction bar encodes grouping which "/" alone loses
      -- beside multiplication or division. Preserve grouped operands too.
      local next_node = nodes[i + 1]
      local left = previous and previous ~= "relation" and previous ~= "open"
        and previous ~= "punctuation" and previous ~= "operator"
      local right = next_node and next_node.kind ~= "relation" and next_node.kind ~= "close"
        and next_node.kind ~= "punctuation" and next_node.kind ~= "operator"
      local composite = node.group_tex or kind == "fraction"
      unicode[#unicode + 1] = composite and (left or right) and grouped(node) or node.unicode
      previous, space_after = kind or "atom", spaced
      significant = significant + 1
      simple = node.simple
    end
  end

  local text = trim((table.concat(unicode):gsub(" +", " ")))
  local number = text:match("^%d+%.?%d*$") or text:match("^%.%d+$")
  return item(text, table.concat(tex), nil, number ~= nil or (significant == 1 and simple))
end

function Parser:sequence(depth, stop)
  if depth > 12 then
    return
  end

  local nodes = {}
  while true do
    local before_space = self.pos
    self:skip_space()
    local char = self:peek()
    if char == "" then
      if stop then
        return
      end
      break
    elseif char == stop then
      self.pos = self.pos + 1
      break
    elseif stop == "right" and self.body:find("^\\right%f[^A-Za-z]", self.pos) then
      self.pos = self.pos + 6
      break
    end

    local gap = self.pos > before_space
    local atom = self:atom(depth)
    if not atom then
      return
    end
    local node = self:scripts(atom, depth)
    if not node then
      return
    end
    node.gap = gap
    nodes[#nodes + 1] = node
  end

  local result = render(nodes)
  if result.unicode ~= "" then
    result.group_tex = #nodes == 1 and nodes[1].group_tex or nil
    return result
  end
end

-- The parser emits a fixed alphabet of TeX tokens, braces generated for arguments,
-- and allowlisted control sequences. No source fragments are passed through.
function M.convert(body)
  if type(body) ~= "string" or #body > 2048 then
    return
  end
  local parser = setmetatable({ body = body, pos = 1 }, Parser)
  local result = parser:sequence(0)
  if result then
    return result.unicode, result.tex
  end
end

return M
