#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export NVIM_LOG_FILE="$work/nvim.log" XDG_RUNTIME_DIR="$work"
if [ -z "${RENDER_MARKDOWN_DIR:-}" ]; then
  config=$(nvim --headless -i NONE -u NONE -n '+lua io.write(vim.fn.stdpath("config"))' +qa)
  RENDER_MARKDOWN_DIR="$config/.plugins/render-markdown.nvim"
fi
if [ ! -f "$RENDER_MARKDOWN_DIR/lua/render-markdown/init.lua" ]; then
  echo '请设置 RENDER_MARKDOWN_DIR 指向已安装的 render-markdown.nvim' >&2
  exit 1
fi
export RENDER_MARKDOWN_DIR
export XDG_CONFIG_HOME="$work/config" XDG_CACHE_HOME="$work/cache"
export XDG_DATA_HOME="$work/data" XDG_STATE_HOME="$work/state"
unset MATH_BASELINE MATH_COMPARE
for test in math parse png kitty dense; do
  nvim --headless -u NONE -i NONE -n --cmd 'set rtp^=.' -l "tests/$test.lua"
done
MATH_BASELINE="$work/original" nvim --headless -u tests/minimal.lua -i NONE -n -l tests/integration.lua
MATH_COMPARE="$work/original" nvim --headless -u tests/minimal.lua -i NONE -n -l tests/integration.lua
nvim --headless -u tests/minimal.lua -i NONE -n -l tests/async.lua
if [ "${KITTY_PTY:-0}" = 1 ]; then
  kitty +runpy 'import runpy; runpy.run_path("tests/kitty_pty.py")'
fi
