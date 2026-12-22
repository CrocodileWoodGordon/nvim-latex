"""Optional transport test using Kitty's native VT parser, without a display server.

Run under kitty +runpy. This checks the TUI byte stream, not GPU rendering.
"""
import fcntl
import os
import pty
import select
import signal
import struct
import termios
import time

from kitty.config import defaults
from kitty.fast_data_types import Screen, set_options

set_options(defaults)
rows, cols = 40, 120
pid, fd = pty.fork()
if pid == 0:
    os.environ.pop("TMUX", None)
    os.environ.pop("TERM_PROGRAM", None)
    os.environ.update(TERM="xterm-kitty", COLORTERM="truecolor")
    os.execlp("nvim", "nvim", "-i", "NONE", "-n", "-u", "tests/minimal.lua",
              "--cmd", "set termguicolors", "--cmd", "highlight Normal guifg=NONE",
              "tests/fixtures/math.md")

fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 1200, 800))


class Terminal:
    def write(self, data):
        # Kitty's native graphics manager writes its own replies here.
        os.write(fd, data)

    def on_da1(self):
        self.write(b"\033[?62;c")

    def set_dynamic_color(self, code, _):
        if code == 10:
            self.write(b"\033]10;rgb:a0a0/a8a8/b7b7\033\\")
        elif code == 11:
            self.write(b"\033]11;rgb:1111/1111/1111\033\\")

    def __getattr__(self, _):
        return lambda *args: None


terminal = Terminal()
screen = Screen(terminal, rows, cols, 100, 10, 20, 0, terminal)
cell = "\U0010eeee"


def drain(seconds):
    until = time.monotonic() + seconds
    while time.monotonic() < until:
        if select.select([fd], [], [], 0.02)[0]:
            data = os.read(fd, 4096)
            assert data, "unexpected TUI exit"
            buf = screen.test_create_write_buffer()
            buf[:len(data)] = data
            screen.test_commit_write_buffer(buf, data)
            screen.test_parse_written_data()


def displayed():
    return "\n".join(str(screen.line(r)) for r in range(rows))


def ready(count, fragment):
    until = time.monotonic() + 12
    while time.monotonic() < until:
        drain(0.05)
        if screen.grman.image_count == count and fragment in displayed():
            drain(0.08)
            if screen.grman.image_count == count and fragment in displayed():
                return
    raise AssertionError(f"expected {count} images, got {screen.grman.image_count}")


def check_grid(cursor_on_pair=False):
    screen.update_only_line_graphics_data()
    images = {}
    for r in range(rows):
        line = screen.line(r)
        for col in range(cols):
            if str(line[col]).startswith(cell):
                color = line.cursor_from(col).fg
                assert color & 255 == 2  # foreground encoded as RGB
                image_id = color >> 8
                info = screen.grman.image_for_client_id(image_id)
                assert info and info["refs.count"] > 0 and info["root_frame_data_loaded"]
                assert info["width"] > 0 and info["height"] > 0
                images.setdefault(image_id, set()).add(r)
    expected = 5 if cursor_on_pair else 7
    assert len(images) == expected, f"expected {expected} distinct virtual placements, got {len(images)}"
    heights = sorted(len(lines) for lines in images.values())
    assert heights[:-2] == [1] * (expected - 2), heights
    assert heights[-2:] == [2, 3], heights
    assert "后面仍有中文" in displayed() and "αᵢ²" not in displayed()


try:
    ready(7, cell)
    check_grid()
    os.write(fd, b"3G")
    ready(5, "$x^2 + y^2 = z^2$")
    check_grid(cursor_on_pair=True)
    assert r"$\alpha_i^2 \leq \beta$" in displayed()
    os.write(fd, b"gg")
    ready(7, cell)
    check_grid()
    os.write(fd, b":MarkdownMath unicode\r")
    ready(0, "αᵢ²")
    assert cell not in displayed()
    os.write(fd, b":MarkdownMath image\r")
    ready(7, cell)
    check_grid()
    os.write(fd, b"i")
    ready(0, "$x^2 + y^2 = z^2$")
    os.write(fd, b"\033")
    ready(7, cell)
    check_grid()
    os.write(fd, b":edit tests/fixtures/typography.md\r")
    ready(6, cell)
    row = next(screen.line(r) for r in range(rows) if str(screen.line(r)).startswith("1 "))
    assert "".join("@" if str(row[c]).startswith(cell) else str(row[c]) for c in range(21)).startswith(
        "1 @ x @ 11 @@ + @ = @"
    )
    digit = screen.grman.image_for_client_id(row.cursor_from(2).fg >> 8)
    assert b"\xa0\xa8\xb7\xff" in digit["data"]
    ink = [i // digit["width"] for i, a in enumerate(digit["data"][3::4]) if a >= 64]
    assert 0.48 <= (max(ink) - min(ink) + 1) / digit["height"] <= 0.58
    os.write(fd, b":RenderMarkdown buf_disable\r")
    ready(0, "1 $1$")
    assert cell not in displayed()
    print("Kitty VT parser + Neovim PTY passed (7 PNGs, RGB grid, switches and deletion)")
finally:
    os.write(fd, b"\033:qa!\r")
    try:
        drain(0.2)
    except (AssertionError, OSError):
        pass
    if not os.waitpid(pid, os.WNOHANG)[0]:
        os.kill(pid, signal.SIGTERM)
        os.waitpid(pid, 0)
    os.close(fd)
