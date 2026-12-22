#!/usr/bin/env python3
"""Copy the current Lua plugin into NvChad and enable it on Markdown files."""

import hashlib
import os
from pathlib import Path
import shutil
import tempfile


ROOT = Path(__file__).resolve().parents[1]
# Exact pre-integration render-markdown.lua from the NvChad configuration.
ORIGINAL = "5d3426d2172196c5ad07619b548621046f8766c08c13bf180860f29efb969c98"


def install():
    home = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
    config = home / (os.environ.get("NVIM_APPNAME") or "nvim")
    spec = config / "lua/plugins/render-markdown.lua"
    target = config / "local/nvim-latex"
    example = ROOT / "examples/render-markdown.lua"
    if "NVIM_MARKDOWN_MATH_DIR" in os.environ:
        raise SystemExit("请先取消 NVIM_MARKDOWN_MATH_DIR，以免覆盖本地插件路径。")
    if spec.is_symlink() or not spec.is_file():
        raise SystemExit(f"无法直接更新 {spec}，请按 README 手动合并。")
    original = spec.read_bytes()
    integrated = original == example.read_bytes()
    if not integrated and hashlib.sha256(original).hexdigest() != ORIGINAL:
        raise SystemExit(f"{spec} 有其他定制，已保留。请按 README 手动合并。")
    if target.is_symlink() or (target.exists() and not (target / ".installed").is_file()):
        raise SystemExit(f"已保留现有的 {target}，请检查插件路径。")

    modules = ROOT / "lua/markdown_math"
    files = {p.name: p.read_bytes() for p in modules.glob("*.lua")}
    if "init.lua" not in files:
        raise SystemExit("缺少 lua/markdown_math/init.lua。")
    current = target / "lua/markdown_math"
    if integrated and files == {p.name: p.read_bytes() for p in current.glob("*.lua")}:
        print(f"已同步，无需更改 {target}")
        return

    with tempfile.TemporaryDirectory(dir=config, prefix=".nvim-latex-") as tmp:
        staged = Path(tmp) / "nvim-latex"
        dest = staged / "lua/markdown_math"
        dest.mkdir(parents=True)
        for name, data in files.items():
            (dest / name).write_bytes(data)
        (staged / ".installed").touch()
        pending = Path(tmp) / spec.name
        shutil.copyfile(example, pending)
        shutil.copymode(spec, pending)

        target.parent.mkdir(exist_ok=True)
        backups = config / "backups"
        backups.mkdir(exist_ok=True)
        backup = Path(tempfile.mkdtemp(dir=backups, prefix="nvim-latex-"))
        shutil.copy2(spec, backup)
        print(f"原配置已备份到 {backup}")
        previous = backup / target.name
        if target.exists():
            target.rename(previous)
        try:
            staged.rename(target)
            if not integrated:
                pending.replace(spec)
        except OSError:
            if not staged.exists():
                target.rename(staged)
            if previous.exists():
                previous.rename(target)
            raise
    print(f"已同步到 {target}。重启 Neovim 后打开 Markdown，默认使用 auto。")


if __name__ == "__main__":
    try:
        install()
    except OSError as error:
        raise SystemExit(f"同步失败，{error}") from error
