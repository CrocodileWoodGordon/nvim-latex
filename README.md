# nvim-latex

在 NvChad 的 Markdown 阅读视图里直接看 LaTeX 公式。用 Normal 模式打开一份 `.md`，插件会先给出离线 Unicode 预览。如果终端确认支持图片、主机能够安全排版，就逐式换成透明 PNG。光标所在行只显示公式源码，不再上下重复预览。光标进入多行公式时会显示整个块的源码，移开后自动恢复渲染。进入 Insert、Replace 或 Visual 时撤下所有公式装饰。

仅处理 `filetype=markdown` 且 `buftype` 为空的缓冲区。扩展只创建窗口范围内的 extmark 和终端图片，不改文件内容、编辑选项、寄存器或撤销历史。保留原来的标题、列表、复选框、链接、代码、圆角表格、普通图片和 `<leader>tm`。不接管 `.tex`、补全、LSP 或竞赛配置。

## 先试用

需要 Neovim 0.13 和已安装的 [render-markdown.nvim 8.13.0](https://github.com/MeanderingProgrammer/render-markdown.nvim/tree/f422cb5c6855f150e2ddcfaf44e7157b98b34f6a)。在仓库根目录运行下面的命令。试用配置会从 `stdpath("config") .. "/.plugins/render-markdown.nvim"` 找原插件。若放在别处，先设置 `RENDER_MARKDOWN_DIR`。

```sh
nvim -u tests/minimal.lua -i NONE -n tests/fixtures/math.md
```

在窗口足够高、光标停在标题上时，执行 `:MarkdownMath status` 应看到 7 个公式。可用 `:MarkdownMath unicode` 检查两个行内式、根式、三个独立块、表格和行末中文。没有图片依赖也可以试用。另一个样例 `tests/fixtures/edges.md` 包含缩进、制表符、折行、转义、注释、异常输入和可折叠的块。

## 接入 NvChad

### 一条命令同步到本机

本机仍使用本文示例接入前的原始配置时，在项目根目录运行以下命令。需要 Python 3，安装后使用插件无需 Python。

```sh
./scripts/install-nvchad.py
```

脚本读取 `XDG_CONFIG_HOME` 和 `NVIM_APPNAME`，默认目标为 `~/.config/nvim`。它先备份 `lua/plugins/render-markdown.lua`，再复制当前版本的 Lua 模块到 `local/nvim-latex` 并接入原渲染器。重启 Neovim 后打开 Markdown 即默认使用 `auto`，优先显示加粗的 288 DPI 公式图片，链路不可用时显示 Unicode。脚本不修改 tmux 或其他插件。

更新时重新运行同一命令即可。内容一致时跳过写入，有其他定制或已有手动安装的插件目录时会停止，按下方步骤合并。回滚到接入前的状态时，将**首次安装**输出的 `backups/nvim-latex-…/render-markdown.lua` 复制回 `lua/plugins/render-markdown.lua` 并重启。回滚某次更新时，同一备份目录中的 `nvim-latex` 是更新前的插件副本。

### 手动安装或合并定制配置

1. **准备插件目录。** 已有本项目时，可直接将环境变量 `NVIM_MARKDOWN_MATH_DIR` 指向项目绝对路径。也可以从项目根目录只复制插件运行所需的 Lua 文件到默认位置，无需复制 Git 元数据。

   ```sh
   target="$HOME/.config/nvim/local/nvim-latex"
   mkdir -p "$target/lua"
   cp -R lua/markdown_math "$target/lua/"
   ```

   从空目录安装时，可在仓库已发布且有访问权限后用 Git 获取项目。默认路径适用于 Linux 上的标准 NvChad 配置目录。自定义 `NVIM_APPNAME` 或 XDG 路径时请相应调整。

   ```sh
   mkdir -p "$HOME/.config/nvim/local"
   git clone git@github.com:CrocodileWoodGordon/nvim-latex.git "$HOME/.config/nvim/local/nvim-latex"
   ```

2. **合并原插件声明。** [完整示例](examples/render-markdown.lua) 基于目标机原有的 `lua/plugins/render-markdown.lua`。先备份原文件到 `lua/plugins` 以外的目录。已有其他定制时只合并下列差异，保留原 `opts`、`ft = { "markdown" }`、快捷键和其他依赖，在已有的 `config` 中只调用一次原插件的 `setup`。

   ```lua
   -- 放在文件开头
   local dir = vim.env.NVIM_MARKDOWN_MATH_DIR or (vim.fn.stdpath("config") .. "/local/nvim-latex")
   local present = vim.uv.fs_stat(dir .. "/lua/markdown_math/init.lua")

   -- 在现有 render-markdown.nvim 的 lazy 插件表里加入本地依赖
   -- dependencies = present and { { dir = dir, name = "nvim-latex" } } or {},

   -- 以下放在原 config = function(_, opts) 的开头
   if present then
     local ok, merged = pcall(function()
       return require("markdown_math").integrate(opts)
     end)
     if ok then
       opts = merged
     else
       vim.notify("MarkdownMath 加载失败，沿用原 Markdown 配置", vim.log.levels.WARN)
     end
   end
   require("render-markdown").setup(opts)
   -- 保留下方原来的 vim.keymap.set("n", "<leader>tm", ...)
   ```

   如果没有现成的渲染器声明，直接把完整示例存为 `lua/plugins/render-markdown.lua`，先用 lazy 安装原插件。不要声明两次。插件打开文件时不会下载解析器、字体、TeX 或其他组件。

3. **重启并检查。** 在 `.md` 里运行 `:verbose nmap <leader>tm`、`:checkhealth render-markdown` 和 `:MarkdownMath`。本地插件路径缺失或加载失败时原有 `opts` 保持有效。接入成功时 `integrate` 会复制选项，串联已有 `on.attach`、`on.render`、`on.clear`，只禁用原插件的 `latex.enabled`。请避免并用其他自动公式处理器。

**回滚**可恢复备份并重启，或移除上述本地依赖和 `integrate` 调用，保留原 `setup(opts)`、原 `latex` 配置与快捷键。无需清理文档、修改系统 runtime 或改动 `.plugins` 内的源码。

## 使用命令

偏好按缓冲区保存，同一文件的分屏共享，卸载后恢复默认。原渲染器的总开关优先，公式命令不会替你打开已关闭的视图。

| 命令 | 效果 |
| --- | --- |
| `:MarkdownMath` 或 `:MarkdownMath status` | 只读显示偏好、当前窗口的 image / unicode / source 数量、Markdown 开关、终端和依赖状态以及降级原因 |
| `:MarkdownMath unicode` | 立即清除当前文档的图片，退订当前探测和生成任务。其他可见文档仍可共用任务 |
| `:MarkdownMath image` | 重新检查当前 UI 和主机依赖，手动失败提示一次，保留图片偏好 |
| `:MarkdownMath auto` | 恢复默认，重新判断当前链路 |
| `<leader>tm`、`:RenderMarkdown toggle` | 同时切换原 Markdown 和公式，示例里 Leader 是空格 |
| `:RenderMarkdown enable`、`disable`、`buf_enable`、`buf_disable`、`buf_toggle` | 维持原插件的全局或缓冲区作用域 |

例如 `偏好 image · 实际 unicode 7 · Markdown 开 · Kitty 查询超时 · 依赖 命令可用`。`source` 表示保留源码，包括光标所在行的公式。只有一行公式的文件会一直显示源码，分屏则按各自的光标位置处理。探测和依赖状态按 UI 共享，强制 Unicode 时仍可看到上次检查结果。手动重试会重新探测共享链路，其他窗口的图片可能短暂回到文字。自动失败不弹通知。

## 依赖与显示范围

| 位置 | 需要的组件 |
| --- | --- |
| 运行 Neovim 的主机，包括 SSH 远端 | Neovim 0.13、render-markdown.nvim。建议有 `markdown` 和 `markdown_inline` 解析器，本机均来自 `$VIMRUNTIME/parser`。Unicode 只用 Lua，不需要 `latex` 解析器、`tree-sitter` CLI、`utftex`、`latex2text` 或 TeX |
| 同一主机，启用 PNG 时 | Linux 下的 `prlimit`（util-linux）、`pdflatex`（含已生成的格式）、`pdftocairo`（Poppler），以及 `standalone.cls`、`amsmath`、`amssymb`、`xcolor`、`graphicx` |
| 眼前的终端 | Unicode 需要相应字体。图片需要单个 TUI、`:set termguicolors?` 显示开启、全链路真彩色，以及能确认 `e=T,U=1` 和 PNG 放置的 Kitty Graphics Protocol 终端。目标版本 Kitty 0.51.1 |
| 使用 tmux 时 | 需要支持双向查询和真彩色占位符的链路，以及允许透传的 pane。插件只封装透传消息，不更改 tmux 配置 |

在运行 Neovim 的主机上手工核对图片依赖。`:MarkdownMath status` 的“命令可用”只表示可执行文件存在，宏包、格式和排版错误在实际编译时单独报告。

```sh
command -v prlimit pdflatex pdftocairo
for name in standalone.cls amsmath.sty amssymb.sty xcolor.sty graphicx.sty; do
  kpsewhich "$name"
done
```

- 支持行内 `$...$`、`\(...\)`，独立单行或跨行的 `$$...$$`、`\[...\]`。可用希腊字母、上下标、分式、根式、求和、积分、箭头、关系、常用函数、配对的 `\left` / `\right`、有限的 ASCII `\text`、`\mathrm` 及大写 `\mathbb`。
- 例如 `\alpha_i^2 \leq \beta` 显示为 `αᵢ² ≤ β`，`\frac{a+b}{c}` 显示为 `(a+b)/c`，`\sqrt{x}` 显示为 `√(x)`。无法完整映射的上下标写成 `^(...)` 或 `_(...)`。
- 块扫描最多 64 行、4096 字节，转换最多 2048 字节、12 层。矩阵环境、自定义宏、任意 TeX、中文公式体、格式错误或未知命令保留原文。金额采用保守的邻接与空白规则，歧义输入可改用 `\(...\)`。
- 语法树提供段落和表格单元范围，原文匹配定界符并排除代码、元数据、注释与链接地址。缺解析器时只扫描能确认边界的简单段落，列表、代码混排行等可能保持源码。原插件自身的普通 Markdown 渲染仍依赖它的解析器。
- 行内图高一格，独立块根据内容占一至六行，单图宽度最多 64 格。表格沿用原插件的列宽。正文水平滚动、diff 视图或原插件关闭时撤下预览。
- 同一行可以有多个图片公式。开启自动折行时，行尾放不下的行内图会整体移到下一屏幕行，原文件中没有新增空格或换行。长段落可用 `:setlocal wrap` 开启折行。若单张图片宽于可用行宽或表格列宽，仅该式退回文字。用 `:MarkdownMath status` 可查看当前窗口的数量和原因。
- 行内公式使用统一的基线和最小行高，避免数字、字母和运算符单独出现时被放大到整行高度。公式字形默认横向收窄 8%。可打开 [字号对照样例](tests/fixtures/typography.md) 比较 `1 $1$` 和 `x $x$`，两边各占一格。TeX 与终端字体的字形会有差异。
- 图片优先采用主题 `Normal` 的前景色。若主题未设置该颜色，在 Kitty 图形查询成功后通过 OSC 10 读取终端正文颜色。终端未返回颜色时，深色背景用 `#ABB2BF`，浅色背景用 `#424852`。切换配色方案或执行 `:MarkdownMath image` 会重新判断。Unicode 预览直接沿用 `Normal`。
- Unicode 中的 `∑ᵢ₌₁ⁿ` 由终端字体绘制，`₌` 等上下标字形通常很小。图片模式保留加粗数学字体和 288 DPI。提高 DPI 会增加传输量，实际可见细节也受终端字号和格数限制。

## 终端、SSH 与 tmux

直接交互式 SSH 登录后在远端启动 Neovim。无需 `DISPLAY`、X11 转发、共享路径、远程控制或常驻服务。图像就在 Neovim 所在主机生成。`$TERM`、`SSH_TTY`、`KITTY_WINDOW_ID` 均不能证明终端能够显示图像。

本实现通过 `nvim_ui_send` 和 `TermResponse` 异步收发，按通道和唯一 ID 过滤回包。先发送带有效一像素数据的 `a=q`，再确认虚拟放置，最后用 `a=T,t=d,f=100,U=1` 分块传送 PNG。每张图收到 `OK` 后才用带颜色的网格占位符替换文字，释放时只删除自己的 ID。采用[协议的虚拟放置和特性查询](https://sw.kovidgoyal.net/kitty/graphics-protocol/)是为了跟随 Neovim 的网格、滚动和浮窗，并获得放置确认。Neovim 0.13 的 [vim.ui.img 默认实现](https://github.com/neovim/neovim/blob/v0.13.0/runtime/lua/vim/ui/img/_kitty.lua)使用绝对坐标并抑制普通发送回执，无法直接满足这些要求。

只支持 Sixel、iTerm2 或旧版 KGP、不能确认虚拟放置、没有可用 TUI、多 UI、超时或回包异常时显示 Unicode。

### Kitty 直连正常，tmux 内超时

tmux 中使用 [DCS 透传](https://man.archlinux.org/man/tmux.1.en#allow-passthrough)。插件会异步读取当前窗格继承后的设置。确认是 `off` 时直接显示 Unicode 并在状态中说明原因。查不到设置时仍会进行协议探测。可在出现问题的窗格中运行以下只读检查。

```sh
tmux show-options -Apv allow-passthrough
tmux display-message -p '#{client_termfeatures}'
```

透传允许窗格内的程序向外层终端发送控制序列。请只在可信环境启用。`on` 仅允许可见窗格透传，不需要 `all`。按需要选择作用范围，插件不会替你执行这些修改。

| 目标 | 操作 |
| --- | --- |
| 临时开启当前窗格 | 在该窗格的 shell 运行 `tmux set-option -p -t "$TMUX_PANE" allow-passthrough on` |
| 新建会话，仅开启首个窗口及其分屏 | 在 tmux 外运行 `tmux new-session -s math \; set-option -w -t math: allow-passthrough on` |
| 当前服务的所有窗口默认开启 | 运行 `tmux set-option -gw allow-passthrough on` |
| 此后启动 tmux 时默认开启 | 在运行 tmux 的主机的 `~/.tmux.conf` 中加入 `set -gw allow-passthrough on`。已启动的服务可再执行上一行命令使其立即生效 |

根据 [tmux 的选项继承规则](https://man.archlinux.org/man/tmux.1.en#OPTIONS)，窗格和窗口的显式设置优先于全局默认值。要让当前窗格恢复继承，在该窗格运行 `tmux set-option -pu -t "$TMUX_PANE" allow-passthrough`。若透传已开仍然超时，请检查回包和真彩色能否经过每一层复用器。更改设置、重连或修好依赖后在 Neovim 运行 `:MarkdownMath image`。

### 插件参数

在 `integrate(opts, {...})` 的第二个参数中调整。SSH 往返较慢时可适当调大 `probe_timeout_ms`。

| 参数 | 默认 | 范围与含义 |
| --- | --- | --- |
| `probe_timeout_ms` | 1000 | 1–15000，每次终端查询或放置确认的超时毫秒数 |
| `timeout_ms` | 4000 | 1–15000，单式生成总时限 |
| `dpi` | 288 | 48–432，PNG 分辨率 |
| `bold` | `true` | 图片采用粗体数学字形，设为 `false` 使用常规字重 |
| `width_percent` | 92 | 75–100 的整数，控制公式图片的横向比例，100 保留 TeX 原始比例 |
| `foreground` | 自动 | 可用 `"#A0A8B7"` 这样的 `#RRGGBB` 值指定公式图片颜色 |
| `concurrency` | 2 | 1–4，同时生成的不同公式数 |
| `cache_size` | 256 | 1–256，常驻缓存的条数。可见图片优先保留，跨窗口同时请求最多 512 个不同的排版结果，重复公式复用同一份 |

## 安全和生命周期

- 解析器只接受有限数学语法并从允许的记号重建 TeX，图片模块再验证一次。禁用文档指定的宏包、文件命令、控制序列拼接、原始特殊字符及 `^^` 编码。转换失败时不会把公式交给 TeX。用固定参数数组启动可信的本机程序，公式不进入 shell 或在线服务。
- 固定模板在私有临时目录排版，清空继承环境并重设 TeX 用户目录，禁用 shell escape、首行格式选择和自动生成字体等操作，限制写路径。`prlimit` 限制 CPU、地址空间 512 MiB、单文件 2 MiB，输出 PNG 最多 4096 × 1024。结束、失败、取消或退出都会清理。安全边界依赖受限语法和可信的系统 TeX 安装，未提供操作系统级文件系统隔离。缺少限制工具时退回文字。
- 按可见范围处理，缓存键包括重建的公式、行内或独立块、前景色、字重、横向比例和 DPI。异步回调只更新缓存，写入显示标记前重新核对文档版本、窗口、模式和开关。任务按当前可见窗口合并订阅，过期结果不能重新启用图片。使用独立的窗口命名空间，重用已关闭窗口的槽位。
- 窗口隔离依赖实验性的 `nvim__ns_set`。为兼容目标锁定版，读取原插件的缓冲区开关和表格宽度接口。升级 Neovim 或原插件后请重新运行测试。

## 验证

在项目根目录运行。测试使用临时 XDG 目录和已有依赖，不自动安装组件。

```sh
./tests/run.sh
KITTY_PTY=1 ./tests/run.sh
```

第二条额外要求本机有 Kitty 0.51.1、完整的图片生成依赖和可用的伪终端。它让 Kitty 自带的 VT 解析器读取真实 Neovim TUI 字节流，验证图片回包、7 个图像 ID、RGB 网格、切换、进入 Insert 和删除。它不会启动图形窗口。单独运行纯 Lua 模块测试可用以下命令。

```sh
for test in parse math png kitty dense; do
  nvim --headless -u NONE -i NONE --cmd 'set rtp^=.' -l "tests/$test.lua"
done
```

### 本次实测

本机为 Neovim 0.13.0、NvChad v2.5 `d042cc975247`、lazy.nvim `306a05526ada`、render-markdown 8.13.0 `f422cb5c6855`，TeX Live 2026、Poppler 26.12.0、util-linux 2.42.4。安装了 Kitty 0.51.1 和 tmux 3.8a。

| 项目 | 结果 |
| --- | --- |
| 公式与安全用例 | 通过。标准样例恰好 7 式，覆盖嵌套、转义、金额、代码、元数据、异常命令、超时、失败和透明 PNG |
| 无界面 Neovim | 通过。接入前后比较原插件的渲染标记，检查标题、代码、列表、表格、链接、各模式和开关、分屏、折叠、滚动、连续编辑、搜索、复制、撤销重做和保存字节 |
| 图片协议与任务 | 通过。模拟成功、明确拒绝、错通道、错 ID、超时、迟到、tmux 包装和受阻。验证去重、取消、缓存命中及缓冲区独立偏好。Kitty 解析器与 PTY 测试通过 |
| 密集行内公式 | 通过。自动化覆盖缓存容量低于可见数量、中文长段落、制表符、换行、改变列数和同一文档的双窗口。另用一篇 422 式的本地文档测试，在 120 列的加高伪终端中由 Kitty 解析器核对 230 张不同的图片和 422 处完整放置 |
| 完整 NvChad 副本 | 通过。在临时 XDG 目录中复制原配置、base46 缓存与 NvChad 已读通知状态，设置 `NVIM_CP_OFFLINE=1`，用同步脚本安装后按默认路径启动。首个及后续文档均为 `auto`，无界面下显示 7 个 Unicode 公式，Kitty 解析器确认 7 个图片位置。检查了开关、快捷键、备份、重复同步和失败回滚。原插件健康检查配置有效，保留原有 HTML、YAML 解析器缺失警告。移走扩展后原渲染可用 |
| 真实 Kitty 窗口、交互式 SSH、SSH + tmux | **未验证**。当前环境限制套接字和网络，无法建立这些会话。上述自动化结果只覆盖程序与协议层 |

### 实际终端复验

1. 在本地 Kitty 中用上面的试用命令打开样例，保证窗口能显示整篇。等待 `:MarkdownMath` 报告 `image 7`，检查同一行的两式、行末中文、三块公式和表格边框。移动光标、滚动、缩放、`:vsplit`、关闭分屏及换文件，确认没有重叠和残影。
2. 在已安装同样配置及依赖的 SSH 主机上重复，不启用图形转发。依次执行 `:MarkdownMath unicode`、`image`、`auto`、`status`，预期切换为纯文字、重新确认图片、自动优选图片。生成期间切回文字或关闭文件，旧图不应重新出现。
3. 用不支持协议的终端重复 SSH 步骤，预期自动 Unicode，无控制码、卡顿或连续通知。手动 `image` 应提示原因。再在已有的透传正常和受阻两种 tmux 会话分别验证，完整链路应显示图片，受阻应回到文字。
4. 用 `tests/fixtures/edges.md` 验证折叠、水平滚动、表格和异常指令。用 `i`、`R`、`v`、`Esc` 和 `<leader>tm` 切换，编辑、撤销并保存，确认操作对象始终是 Markdown 源码。
