local uv = vim.uv or vim.loop
local png = require('markdown_math.png')
local math_parser = require('markdown_math.math')
local real_system, real_exepath = vim.system, vim.fn.exepath
local expression = [[\sum_{i=1}^{n}i=\frac{n(n+1)}{2}]]

local function wait_for(predicate)
  assert(vim.wait(7000, predicate, 5), 'timed out waiting for PNG test')
end

local function start(tex, opts, color, block)
  local calls = {}
  local cancel = png.start(tex, block ~= false, color or 'DADADA', opts, function(result, reason)
    assert(not vim.in_fast_event())
    calls[#calls + 1] = { result = result, reason = reason }
  end)
  assert(#calls == 0, 'callback must be asynchronous')
  return calls, cancel
end

local function wait_for_call(calls)
  wait_for(function()
    return #calls == 1
  end)
  return calls[1]
end

local jobs = {}
vim.fn.exepath = function(name)
  return '/mock-bin/' .. name
end
vim.system = function(command, opts, callback)
  assert(opts.clear_env and opts.stdout == false and opts.stderr == false)
  assert(opts.env.TEXMFHOME == opts.cwd and opts.env.TMPDIR == opts.cwd)
  if vim.fn.has('unix') == 1 then
    assert(bit.band(assert(uv.fs_stat(opts.cwd)).mode, 511) == 448, 'work directory must be private')
  end
  assert(command[1]:match('prlimit$') and vim.tbl_contains(command, '--fsize=2097152'))
  local job = { command = command, cwd = opts.cwd, callback = callback }
  function job:kill(signal)
    assert(signal == 9)
    self.killed = true
  end
  jobs[#jobs + 1] = job
  return job
end

assert(png.check())
vim.fn.exepath = function(name)
  return name == 'prlimit' and '' or '/mock-bin/' .. name
end
local available, reason = png.check()
assert(not available and reason:find('prlimit', 1, true))
assert(wait_for_call(start(expression)).reason == reason)
vim.fn.exepath = function(name)
  return '/mock-bin/' .. name
end

for _, unsafe in ipairs({ [[\input{blocked}]], [[x\write{blocked}]], [[x\csname test\endcsname]], [[x%y]], [[\unknown{x}]] }) do
  assert(wait_for_call(start(unsafe)).reason:find('安全', 1, true))
end
assert(wait_for_call(start(expression, {}, 'FFFFFF}')).reason:find('参数', 1, true))
assert(#jobs == 0, 'invalid input must never start TeX')

local cancelled_before_spawn, cancel_before_spawn = start(expression)
cancel_before_spawn()
vim.wait(25, function() return false end, 5)
assert(#jobs == 0 and #cancelled_before_spawn == 0)

local failed = start(expression)
wait_for(function() return #jobs == 1 end)
local tex_job = jobs[1]
assert(vim.tbl_contains(tex_job.command, '-no-shell-escape'))
assert(vim.tbl_contains(tex_job.command, '-no-parse-first-line'))
local source = table.concat(vim.fn.readfile(tex_job.cwd .. '/formula.tex'), '\n')
assert(source:find('\\documentclass', 1, true) and source:find('DADADA', 1, true))
assert(source:find('\\boldmath', 1, true))
assert(source:find('\\scalebox{0.92}[1]', 1, true))
assert(source:find('\\ht\\markdownmathbox=8.75pt', 1, true))
assert(source:find('\\dp\\markdownmathbox=2.75pt', 1, true))
assert(source:find('>1023pt', 1, true) and source:find('>255pt', 1, true))
tex_job.callback({ code = 1, signal = 0, stderr = 'private payload' })
local failure = wait_for_call(failed)
assert(not failure.result and failure.reason:find('排版', 1, true))
assert(not failure.reason:find('private', 1, true) and not uv.fs_stat(tex_job.cwd))

local invalid_png = start(expression)
wait_for(function() return #jobs == 2 end)
jobs[2].callback({ code = 0, signal = 0 })
wait_for(function() return #jobs == 3 end)
local png_job = jobs[3]
assert(vim.tbl_contains(png_job.command, '-transp'))
assert(vim.tbl_contains(png_job.command, '288'))
vim.fn.writefile({ 'not a PNG file' }, png_job.cwd .. '/formula.png')
png_job.callback({ code = 0, signal = 0 })
assert(wait_for_call(invalid_png).reason:find('PNG', 1, true))
assert(not uv.fs_stat(png_job.cwd))

local timed_out = start(expression, { timeout_ms = 25 })
wait_for(function() return #jobs == 4 end)
local timeout_job = jobs[4]
assert(wait_for_call(timed_out).reason:find('超时', 1, true))
assert(timeout_job.killed and not uv.fs_stat(timeout_job.cwd))
timeout_job.callback({ code = 0, signal = 0 })

local cancelled, cancel = start(expression)
wait_for(function() return #jobs == 5 end)
local cancelled_job = jobs[5]
cancel()
cancel()
assert(cancelled_job.killed and not uv.fs_stat(cancelled_job.cwd))
cancelled_job.callback({ code = 0, signal = 0 })
vim.wait(25, function() return false end, 5)
assert(#jobs == 5 and #timed_out == 1 and #cancelled == 0, 'late results must be ignored')

vim.system, vim.fn.exepath = real_system, real_exepath
available, reason = png.check()
if available and vim.fn.executable('kpsewhich') == 1 then
  for _, package in ipairs({ 'standalone.cls', 'amsmath.sty', 'amssymb.sty', 'xcolor.sty', 'graphicx.sty' }) do
    if vim.system({ 'kpsewhich', package }, { timeout = 2000 }):wait().code ~= 0 then
      available, reason = false, '缺少 ' .. package
      break
    end
  end
end
if available then
  local _, safe = math_parser.convert(expression)
  local inline = wait_for_call(start(assert(safe), {}, 'DADADA', false))
  local block = wait_for_call(start(safe, {}, 'DADADA'))
  assert(inline.result, inline.reason)
  assert(block.result, block.reason)
  assert(block.result.bytes:sub(1, 8) == '\137PNG\r\n\26\n')
  assert(block.result.bytes:byte(26) == 6, 'expect RGBA PNG')
  assert(block.result.height > inline.result.height and block.result.width > 10)
  local low = wait_for_call(start(safe, { dpi = 144 }, 'DADADA'))
  assert(low.result and block.result.height >= low.result.height * 2 - 1)
  assert(block.result.width >= low.result.width * 2 - 1)
  local regular = wait_for_call(start(safe, { bold = false }, 'DADADA'))
  assert(regular.result and regular.result.bytes ~= block.result.bytes)
  local original_width = wait_for_call(start(safe, { width_percent = 100 }, 'DADADA'))
  assert(original_width.result.height == block.result.height)
  assert(math.abs(block.result.width / original_width.result.width - 0.92) < 0.015)
  local digit = wait_for_call(start('1', {}, 'A0A8B7', false)).result
  local letter = wait_for_call(start('x', {}, 'A0A8B7', false)).result
  assert(digit.height == letter.height and digit.width < digit.height * 0.6)
  print('real PNG generation passed')
else
  print('real PNG generation skipped (' .. reason .. ')')
end
print('PNG failure, timeout, validation and cancellation passed')
