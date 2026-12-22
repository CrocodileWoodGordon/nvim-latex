local M = { default_dpi = 288, max_dpi = 432, default_width_percent = 92 }

local uv = vim.uv or vim.loop
local max_file = 2 * 1024 * 1024
local max_width, max_height = 4096, 1024
local tools = { 'pdflatex', 'pdftocairo', 'prlimit' }
local template = [[
\documentclass[border={0.25pt 0.5pt 0.25pt 0.5pt}]{standalone}
\usepackage{amsmath,amssymb,xcolor,graphicx}
\newsavebox{\markdownmathbox}
\begin{document}
%s%%
\color[HTML]{%s}%%
\sbox{\markdownmathbox}{$%s %s$}%%
\ifdim\dimexpr\ht\markdownmathbox+\dp\markdownmathbox\relax=0pt\errmessage{Empty formula}\fi
\ifdim\ht\markdownmathbox<8.75pt\ht\markdownmathbox=8.75pt\fi
\ifdim\dp\markdownmathbox<2.75pt\dp\markdownmathbox=2.75pt\fi
\ifdim\wd\markdownmathbox>%dpt\errmessage{Formula too wide}\fi
\dimen0=\dimexpr\ht\markdownmathbox+\dp\markdownmathbox\relax
\ifdim\dimen0>%dpt\errmessage{Formula too tall}\fi
\scalebox{%s}[1]{\usebox{\markdownmathbox}}%%
\end{document}
]]

local function executables()
  if type(vim.system) ~= 'function' then
    return nil, 'Neovim 缺少 vim.system'
  end
  local paths = {}
  for _, tool in ipairs(tools) do
    local path = vim.fn.exepath(tool)
    if path == '' then
      return nil, '缺少图片依赖 ' .. tool
    end
    paths[tool] = vim.fn.fnamemodify(path, ':p')
  end
  return paths
end

function M.check()
  local paths, reason = executables()
  return paths ~= nil, reason
end

local function uint32(bytes, offset)
  local a, b, c, d = bytes:byte(offset, offset + 3)
  return ((a * 256 + b) * 256 + c) * 256 + d
end

local function read_png(path)
  local file = uv.fs_open(path, 'r', 0)
  if not file then
    return nil
  end
  local stat = uv.fs_fstat(file)
  local bytes
  if stat and stat.type == 'file' and stat.size >= 45 and stat.size <= max_file then
    bytes = uv.fs_read(file, stat.size, 0)
  end
  uv.fs_close(file)
  if not bytes or #bytes ~= stat.size or bytes:sub(1, 16) ~= '\137PNG\r\n\26\n\0\0\0\13IHDR'
      or bytes:sub(-12, -5) ~= '\0\0\0\0IEND' then
    return nil
  end

  local width, height = uint32(bytes, 17), uint32(bytes, 21)
  local color_type = bytes:byte(26)
  if width < 1 or width > max_width or height < 1 or height > max_height
      or (color_type ~= 6 and color_type ~= 4) then
    return nil
  end
  return { bytes = bytes, width = width, height = height }
end

local function bounded_number(value, default, minimum, maximum)
  if type(value) ~= 'number' or value ~= value or value < minimum or value > maximum then
    return default
  end
  return math.floor(value)
end

-- The math parser reconstructs the entire expression from a limited grammar.
-- Only its generated TeX is inserted in the document, even for direct callers.
function M.start(tex, block, fg, opts, callback)
  opts = opts or {}
  local finished, dir, timer, job

  local function cleanup()
    if dir then
      vim.fn.delete(dir, 'rf')
    end
  end

  local function finish(result, reason)
    finished = true
    if timer then
      timer:stop()
      timer:close()
      timer = nil
    end
    cleanup()
    if result or reason then
      callback(result, reason)
    end
  end

  local function kill()
    if job then
      pcall(job.kill, job, 9)
    end
  end

  vim.schedule(function()
    if finished then
      return
    end

    if type(tex) ~= 'string' or #tex > 8192 or type(fg) ~= 'string' or not fg:match('^%x%x%x%x%x%x$') then
      finish(nil, '图片排版参数无效')
      return
    end
    local _, safe_tex = require('markdown_math.math').convert(tex)
    if not safe_tex or #safe_tex > 8192 then
      finish(nil, '公式超出安全排版语法或长度限制')
      return
    end

    local paths, reason = executables()
    if not paths then
      finish(nil, reason)
      return
    end

    dir = uv.fs_mkdtemp(vim.fn.tempname() .. '-markdown-math-XXXXXX')
    if not dir then
      finish(nil, '无法创建私有图片工作目录')
      return
    end
    local dpi = bounded_number(opts.dpi, M.default_dpi, 48, M.max_dpi)
    -- Bound the raster *before* invoking Poppler, including both borders.
    local width = math.min(1500, math.floor(max_width * 72 / dpi) - 1)
    local height = math.min(350, math.floor(max_height * 72 / dpi) - 1)
    local weight = opts.bold == false and '' or '\\boldmath'
    -- Minimum ascent and descent give short glyphs a shared baseline and
    -- a 12.5pt line box including the border. Taller formulas grow naturally.
    local percent = bounded_number(opts.width_percent, M.default_width_percent, 75, 100)
    local scale = percent == 100 and '1' or '0.' .. percent
    local body = template:format(weight, fg, block and '\\displaystyle' or '\\textstyle', safe_tex, width, height, scale)
    local file = uv.fs_open(dir .. '/formula.tex', 'wx', 384)
    local written = file and uv.fs_write(file, body, 0)
    if file then
      uv.fs_close(file)
    end
    if written ~= #body then
      finish(nil, '无法写入图片工作文件')
      return
    end

    local timeout = bounded_number(opts.timeout_ms, 4000, 1, 15000)
    local settings = {
      cwd = dir,
      clear_env = true,
      env = {
        LC_ALL = 'C',
        TMPDIR = dir,
        XDG_CONFIG_HOME = dir,
        XDG_CACHE_HOME = dir,
        XDG_DATA_HOME = dir,
        TEXMFHOME = dir,
        TEXMFCONFIG = dir,
        TEXMFVAR = dir,
      },
      stdout = false,
      stderr = false,
    }

    local function run(command, failure, success)
      local args = {
        paths.prlimit, '--core=0', '--fsize=' .. max_file, '--as=536870912',
        '--cpu=' .. math.ceil(timeout / 1000), '--',
      }
      vim.list_extend(args, command)
      local ok, process = pcall(vim.system, args, settings, vim.schedule_wrap(function(result)
        job = nil
        if finished then
          cleanup()
        elseif result.code ~= 0 or result.signal ~= 0 then
          finish(nil, failure)
        else
          success()
        end
      end))
      if ok then
        job = process
      else
        finish(nil, '无法启动图片生成进程')
      end
    end

    timer = vim.defer_fn(function()
      timer = nil -- vim.defer_fn closes the timer before calling this function.
      if not finished then
        kill()
        finish(nil, '图片生成超时')
      end
    end, timeout)
    run({
      paths.pdflatex, '-no-shell-escape', '-halt-on-error', '-interaction=batchmode',
      '-no-parse-first-line', '-no-mktex=fmt', '-no-mktex=tfm', '-no-mktex=pk', '-no-mktex=tex',
      '-cnf-line=openout_any=p', 'formula.tex',
    }, '公式排版失败，检查 TeX 宏包或公式尺寸', function()
      run({ paths.pdftocairo, '-singlefile', '-png', '-transp', '-r', tostring(dpi), 'formula.pdf', 'formula' },
        'PDF 转 PNG 失败', function()
          local result = read_png(dir .. '/formula.png')
          if result then
            finish(result)
          else
            finish(nil, 'PNG 无效、超出尺寸或体积限制')
          end
        end)
    end)
  end)

  return function()
    if not finished then
      kill()
      finish()
    end
  end
end

return M
