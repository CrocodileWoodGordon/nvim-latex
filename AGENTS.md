# AGENTS.md · 为 Neovim 的 Markdown 阅读视图增加数学公式

## 1. 任务和交付范围

在本项目实现并验证一个可接入现有 NvChad 配置的 Lua 扩展。用户在终端中打开 `.md`，进入 Normal 模式就能在原文位置阅读 LaTeX 公式。本地和 SSH 使用相同逻辑。终端链路支持内嵌图片且能安全生成图片时优先显示图片，否则显示可读的 Unicode 数学表达式。用户可通过 `:` 命令随时切换。保留现有普通 Markdown 渲染和编辑体验。

- **工作目录**为这份文件所在的项目。即使目录里仅有本文件，也要能开始开发。默认在这里交付独立插件、可直接合并的 NvChad 配置示例、中文使用说明和测试。若项目本身就是目标配置仓库，直接在仓库内做最小集成。未经用户指定，不部署到项目外的实际配置或远端。
- **工作边界**限于 `filetype=markdown` 的普通文件缓冲区。无需浏览器、外部预览窗、悬停触发、X11 转发或本地守护进程。保留 `.tex`、普通 Markdown 图片、LSP、补全、竞赛和调试配置的原行为。
- **交付依据**是第 3、4 节的用户行为和第 7 节的验收结果。命令名、作用域和首选后端为本规划所定的默认值。技术路线可按实测调整，在 README 记录原因，保留这些行为。

## 2. 已调查的目标环境

以下为 2026-12-22 的本机快照。已核对实际配置、锁文件和插件源码，并在临时 XDG 目录内用配置副本加载了 Markdown 样例。移到新项目或 SSH 主机后重新检查运行环境，避免把本机路径或探测结论写死。

| 位置 | 已确认的情况及影响 |
| --- | --- |
| `~/.config/nvim/init.lua`、`lua/configs/lazy.lua` | Neovim `0.13.0`，NvChad `v2.5`（`d042cc975247`），lazy.nvim（`306a05526ada`）导入 `plugins`。生效的插件目录为 `stdpath("config") .. "/.plugins"`。另有旧目录 `~/.local/share/nvim/lazy`。设 `NVIM_CP_OFFLINE=1` 可关闭这份配置的缺失插件自动安装。 |
| `lua/plugins/render-markdown.lua` | `MeanderingProgrammer/render-markdown.nvim` 按 `ft = { "markdown" }` 加载。保留标题、代码块、分隔线、列表、复选框、圆角表格和 `<leader>tm` → `:RenderMarkdown toggle`（Leader 为空格）。配置中未单独设置 `latex`。没有加载 `snacks.nvim`、`image.nvim` 或另一套 Markdown 渲染器。 |
| `lazy-lock.json`、`.plugins/render-markdown.nvim` | 版本 `8.13.0`，提交 `f422cb5c6855f150e2ddcfaf44e7157b98b34f6a`。原插件默认渲染模式为 `n/c/t`，启用 `anti_conceal`。实测渲染时 `conceallevel=3`、`concealcursor=""`。不要为了公式全局改这些选项。 |
| `lua/plugins/competitive.lua`、`.plugins/NvChad/lua/nvchad/` | `nvim-treesitter` 为 `main`（`4916d6592ede`），配置安装目录为 `stdpath("config") .. "/.treesitter"`。NvChad 在 FileType 尝试启动 Tree-sitter。当前 `markdown` 和 `markdown_inline` 实际来自 `$VIMRUNTIME/parser`，均可用。`latex` 解析器和 `tree-sitter` CLI 缺失。 |
| 终端和命令 | 本机有 Kitty `0.51.1`、`TERM=xterm-kitty`、tmux `3.8a`，调查会话没有 SSH 或 tmux 标志。有 `pdflatex`、`latex`、`dvipng`、`pdftocairo`、`standalone.cls`、`amsmath`、`amssymb`、`xcolor`。未找到 `tectonic`、ImageMagick 的 `magick` / `convert`、`utftex` 或 `latex2text`。 |

### 可复现的样式基线

若新项目访问不到原配置，用以下原始选项复现普通 Markdown 视图，并保留上表中的按文件类型加载和快捷键设置。实际接入时合并到已有配置，避免重复声明插件。

```lua
local opts = {
  heading = {
    sign = false,
    icons = { "", "", "", "", "", "" },
    width = { "full", "full", "full", "block", "block", "block" },
  },
  code = {
    sign = false,
    width = "block",
    right_pad = 1,
  },
  dash = { icon = "─" },
  bullet = { icons = { "●", "○", "◆", "◇" } },
  checkbox = {
    unchecked = { icon = "󰄱 " },
    checked = { icon = "󰱒 " },
  },
  pipe_table = { preset = "round" },
}
require("render-markdown").setup(opts)
```

### 当前公式缺失的原因

在测试文件中执行 `:checkhealth render-markdown` 后，确认配置有效，普通 Markdown 已有渲染标记。内置 `latex.enabled`、`inline`、`block` 均为真，但健康检查同时报告缺少 `latex` 解析器和两个转换器。`/usr/bin/latex` 是排版程序，不能代替 Tree-sitter 解析器。原插件的 [LaTeX 处理器](https://github.com/MeanderingProgrammer/render-markdown.nvim/blob/f422cb5c6855f150e2ddcfaf44e7157b98b34f6a/lua/render-markdown/handler/latex.lua) 用 `utftex`、`latex2text` 转成 Unicode，还会等待子进程。只设置 `enabled = true` 无法补齐依赖或提供终端图片。详见[当前锁定版说明](https://github.com/MeanderingProgrammer/render-markdown.nvim/blob/f422cb5c6855f150e2ddcfaf44e7157b98b34f6a/README.md)。

### 已验证的部分

用可信的求和、分式、根号样例跑通了 `pdflatex → pdftocairo`，得到 256 × 63 的透明 PNG。拦截 `nvim_ui_send` 后验证了 `vim.ui.img` 会分块直传 PNG、按 ID 移动和删除。伪终端注入不同的 Kitty 回复，验证了 `TermResponse` 能收到查询 ID 和状态。以上只覆盖局部链路，真实终端画面、SSH 和 tmux 仍须按第 7 节验收。

## 3. 用户行为和命令

### 阅读和编辑

1. 打开 Markdown 即自动工作，首个缓冲区和后续缓冲区一致。Normal 模式下，行内公式在句中替换所占区域，前后文字及同一行的其他公式保持可读。独立公式按块排版，预留足够高度，不覆盖相邻行。图像与 Unicode 对同一公式互斥。
2. 尊重现有光标行显示源码的习惯。若当前行因 `anti_conceal` 显示源码，可将该行的公式预览临时放在紧邻的虚拟行，移开后恢复原位。只有一行公式的文件在 Normal 下也要能看到结果。进入 Insert、Replace 或 Visual 时撤下公式装饰并显示完整源码，回到 Normal 自动渲染最新内容。原插件的其他模式配置保持不变。
3. 所有结果只影响显示。移动、选中、复制、搜索、撤销、保存均操作原始 Markdown。不得向缓冲区写入替换文字、占位符或转义序列，不改变 `modified`、撤销历史、寄存器和保存内容。
4. `<leader>tm`、`:RenderMarkdown` 的 `enable`、`disable`、`toggle` 及其 `buf_enable`、`buf_disable`、`buf_toggle` 继续生效。关闭时连同图片、虚拟行和公式遮盖一起撤下。重新开启后按之前的偏好显示。公式命令不得擅自打开已关闭的 Markdown 渲染。

### 手动切换

在 Markdown 缓冲区注册 `:MarkdownMath`，提供子命令补全。默认 `auto`。选择仅在当前缓冲区存活期间有效，同一缓冲区的分屏共享偏好，其他文档互不影响。切换立即刷新，无需保存、重开或重启。

| 命令 | 预期效果 |
| --- | --- |
| `:MarkdownMath image` | 主动重试图片能力和依赖检查，允许覆盖自动判断的缓存。可用时显示图片。不可用时继续显示 Unicode，明确提示原因并保留图片偏好。 |
| `:MarkdownMath unicode` | 强制纯文本显示，立即移除旧图，取消当前缓冲区对图形探测和生成任务的订阅，清理不再需要的任务。迟到的回调不能切回图片。 |
| `:MarkdownMath auto` | 清除手动覆盖，重新判断当前链路，按第 4 节选择。 |
| `:MarkdownMath status` 或 `:MarkdownMath` | 只读报告偏好、实际显示、Markdown 开关、终端探测和依赖状态、降级原因。部分失败时区分每种结果的数量。示例为 `偏好 image · 实际 unicode · Kitty 查询超时`。 |

非法参数只显示用法并保持现状。非 Markdown 缓冲区不附加渲染器。自动降级避免刷屏，手动失败给一次可操作的提示。命令与诊断不得泄露 SSH 地址、文件内容或完整公式。

## 4. 公式识别、显示和 SSH 判定

### 公式边界和转换质量

- 支持行内 `$...$`、`\(...\)`，独立成块的 `$$...$$`、`\[...\]`。块公式支持单行与多行。正确处理一行多式、嵌套花括号、中文与标点、缩进、反斜杠转义。暂不要求无定界符的任意 TeX 文档或自定义宏包。
- 优先从 `markdown` 和 `markdown_inline` 语法树提取范围。实测美元公式在 `markdown_inline` 中有 `latex_block` 节点，`\(...\)`、`\[...\]` 的定界符会被识别成 `backslash_escape`，`$5 和 $10` 也可能被错误识别。结合原文做成对匹配、转义奇偶检查、金额过滤和范围去重，避免只依赖全文正则或节点名称。
- 排除行内代码、围栏和缩进代码块（含 `latex`、`markdown` 围栏）、前置元数据、注释、链接地址、转义美元、普通金额、空式和未闭合公式。不要跨段吞掉正文。语法树缺失时仅在能可靠排除代码的范围内使用保守扫描，无法确认就保留原文。
- 图片应有数学排版和透明背景，前景随主题可读。Unicode 必须能独立工作，至少覆盖常见希腊字母、上下标、运算与关系符、箭头、分式、根号、求和和积分。例子包括 `\alpha_i^2 \leq \beta` → `αᵢ² ≤ β`、`\frac{a+b}{c}` → `(a+b)/c`、`\sqrt{x}` → `√(x)`。缺少对应字符时用括号与 `^(...)`、`_(...)` 保留作用域。未知命令不能静默丢失或改变数学意义。
- 单个公式失败只影响该式。降级顺序为图片 → Unicode → 原始 LaTeX。只有确定有可显示的结果后才遮盖源码。转换器无输出、返回错误或超时都不能留下空白。

### 选择显示方式

SSH 场景指用户通过交互式 SSH 登录后在远端运行 Neovim。解析和生成发生在运行 Neovim 的主机，显示发生在用户眼前的终端。`SSH_CONNECTION`、`SSH_TTY`、`TERM`、`KITTY_WINDOW_ID`、`DISPLAY` 和 `TMUX` 只提供线索。没有图形桌面也可以显示图片。

| 条件，按顺序判断 | 实际显示 |
| --- | --- |
| Markdown 渲染已关闭或进入编辑、选择状态 | 撤下公式装饰，保留偏好 |
| 手动 `unicode` | 直接走 Unicode，不发图形查询 |
| `auto` 或 `image` 且当前链路验证成功、图片生成和放置可用 | 本地与 SSH 均显示内嵌图片，行内和块公式都要支持 |
| 尚在探测、无可用 TUI、链路不支持、超时、缺依赖或生成失败 | 先显示 Unicode，当前请求仍有效且图片就绪时才替换 |
| 该式无法可靠转换为 Unicode | 完整源码，其他公式正常显示 |

1. **首个图形后端**应兼容本机 Kitty，支持 [Kitty Graphics Protocol](https://sw.kovidgoyal.net/kitty/graphics-protocol/)（KGP）。按后端能力选择，其他终端支持同一协议时也能使用。对仅有 Sixel 或 iTerm2 协议的终端，若尚无相应后端则走 Unicode，并在文档明确支持范围。
2. **异步探测**在首个需要图片的 Markdown 视图建立后进行。可用 `nvim_ui_send` 和 [`TermResponse`](https://github.com/neovim/neovim/blob/v0.13.0/runtime/doc/autocmd.txt#L1224)，先监听再发送带唯一 ID 的 KGP `a=q` 有效小图查询。只处理匹配通道和 ID 的回复，收到 `OK` 才判成功，明确错误立即回退，忽略不相关响应。对额外功能如 KGP 占位符单独验证。建议超时约 1 秒、可配置，等待期间不阻塞编辑。按 UI 会话缓存，重连、重新附加或手动重试时失效。无 TTY 或已知会回显控制码的终端不发送探测。多 UI 无法隔离时保守回退。
3. **SSH 数据传输**使用协议直传图像字节。对 KGP 使用 `t=d`、PNG `f=100` 和分块传输。不可让本地终端打开远端路径、临时文件或共享内存。无需 SSH 转发显示服务器、同步文件或启用 Kitty 远程控制。KGP 用来定位图片的特殊 Unicode 占位符仍属于图片模式，不能充当无图形时的数学文本。
4. **终端复用器**场景需验证 SSH + tmux 下的查询、回包、传图、定位和删除。若需[透传](https://man.archlinux.org/man/tmux.1.en#allow-passthrough)，使用适配的协议封装，说明 `allow-passthrough` 前提，禁止自动改用户 tmux 配置。透传可用就显示图片，受阻或不确定时稳定显示 Unicode。不得向正文或命令行漏出控制序列。

## 5. 建议实现与约束

### 接入原插件

- 建议使用 `lua/markdown_math/init.lua` 作为插件入口，按需分离公式识别、Unicode 转换、图片生成、协议探测和窗口显示。给出合并到 `lua/plugins/render-markdown.lua` 的最小示例。可沿用本机 `local/cp-cache.nvim` 的 lazy 本地 `dir` 依赖写法，路径可配置。复用原 `require("render-markdown").setup(opts)`，加载失败仍保证原 Markdown 正常。
- 建议由本扩展统一管理两种公式显示。在调用原插件 `setup` 前，确认扩展可加载，初始化 `opts.latex` 并设置 `opts.latex.enabled = false`，让原插件只退出公式渲染。避免同时启用其他自动公式处理器。保留已有选项和回调。切换时更新扩展状态，不反复调用原插件的 `setup`。不直接改 `.plugins`、系统 runtime 或默认升级整个插件集。
- 用原插件 `on.attach`、`on.render`、`on.clear` 配合窗口事件。实测 `buf_disable` 后全局 `get()` 仍可为真，重绘也会连续触发 `clear → render`。跟踪缓冲区实际状态，合并同一轮重绘事件，防止误判为永久关闭或旧图闪回。使用独立命名空间、自动命令组及图片 ID，只清理本扩展的资源。

### 后端与依赖

- **文字**优先提供小型纯 Lua 转换器或等效的离线实现，让没有 TeX、`latex` 解析器和外部转换器的 SSH 主机也能读常用公式。可按需扩展 `utftex` 或 `latex2text`。本机 Pandoc 对部分根式、分式、求和会直接返回源码，不能单独满足验收。
- **生成图片**可复用现有 `pdflatex` 和 `pdftocairo`。固定最小模板，限定数学内容，`standalone` 裁边，`amsmath`、`amssymb`、`xcolor` 排版。已验证的命令参数见下方，仅用于受控输入。若采用其他数学渲染库，须验证离线使用和所需语法。
- **放置图片**优先试验 Neovim 0.13 的 [`vim.ui.img`](https://github.com/neovim/neovim/blob/v0.13.0/runtime/lua/vim/ui/img.lua) 和[底层 KGP 实现](https://github.com/neovim/neovim/blob/v0.13.0/runtime/lua/vim/ui/img/_kitty.lua)。`set(png_bytes, opts)` 返回 ID，`set(id, opts)` 移动，`del(id)` 精确删除。坐标从 1 起，尺寸单位为终端格。该接口仍属实验性质，调用前做能力检查。其私有 `_supported` 会等待响应，普通发送抑制回执，`set` 返回 ID 不能证明终端已显示。不要依赖私有探测或调用 `del(math.huge)`。布局、透传能力不足时换用验证过的适配器。
- **备选方案**可评估 [snacks.nvim 的 image 模块](https://github.com/folke/snacks.nvim/blob/main/docs/image.md) 或 [mdmath.nvim](https://github.com/Thiago4532/mdmath.nvim)。前者涉及自动透传配置和文档图片处理，后者要求 ImageMagick 等依赖及 KGP 占位符。采用前验证能关闭无关功能，保留纯文本和生命周期控制。独立提取 Markdown 公式范围时无需安装 `latex` 解析器。若确实需要，按[锁定的 nvim-treesitter main 版本](https://github.com/nvim-treesitter/nvim-treesitter/blob/4916d6592ede8c07973490d9322f187e07dfefac/README.md) 安装，先核对 CLI、编译器和查询路径。

```sh
pdflatex -no-shell-escape -halt-on-error -interaction=nonstopmode example.tex
pdftocairo -singlefile -png -transp -r 144 example.pdf example
```

### 排版、性能和安全

- 用 extmark、`virt_text`、`virt_lines` 和局部遮盖预留位置，按窗口跟踪图片。严格区分 Tree-sitter 的字节列、文本显示宽度和屏幕坐标。处理中文、制表符、行号、换行、折叠、水平滚动、分屏和浮窗遮挡。表格内的公式不能破坏边框。放不下时可缩放或逐式回退到文字。
- 可见范围优先，按公式内容、行内或块级、字体尺寸、主题和渲染参数缓存，限制缓存容量。去抖、去重并限制并发。用 `vim.system` 的异步回调或同等机制执行外部任务，禁止在频繁事件里同步等待或每次移动都重编译。窗口尺寸改变时尽量只重新定位。
- 应用异步结果前核对缓冲区、窗口、`changedtick`、模式、请求序号和开关状态。切模式、改文、关窗、卸载缓冲区、离开标签页、重连或退出时撤下已失效的装饰，取消或丢弃过期任务，释放临时文件、定时器和图片。相同缓冲区在多个窗口显示时，单个窗口的清理不得影响其他窗口。
- Markdown 内容视为不可信。优先解析允许的数学语法并从受限结构生成排版输入。使用参数列表调用程序。禁止将文档内容拼入 shell 命令、执行文中命令或加载文档指定的宏包。不得让公式读写其他用户文件或将公式提交到在线服务。完整 TeX 引擎只处理经过严格限制或有效隔离的输入。禁用 shell escape，限制文件访问、工作目录、时间、输出体积和图片尺寸。使用私有临时目录和固定参数，成功失败均清理。单靠 `-no-shell-escape` 或危险词黑名单无法覆盖文件访问。无法安全处理的公式走文字或原文。参见 [TeX Live 安全说明](https://www.tug.org/texlive/doc/texlive-en/texlive-en.pdf#page=4)。

## 6. 开发顺序与交付物

| 阶段 | 具体工作 | 进入下一阶段的依据 |
| --- | --- | --- |
| 1. 固定基线 | 建立最小启动配置、样例与原插件回归测试。核对 `nvim --version`、`:checkhealth render-markdown`、`:verbose nmap <leader>tm`、解析器路径、外部程序和终端能力。 | 能复现原 Markdown 样式和开关行为，记录本机与目标机的差异。 |
| 2. 完成 Unicode | 实现范围提取、转换、显示与清理。接入原渲染开关，注册命令和状态查询。 | 无图片依赖也能处理行内与多行，切换模式、编辑和保存均通过测试。 |
| 3. 接入图片 | 分开测试公式生成和终端显示。实现异步查询、SSH 直传、偏好切换、逐式回退、缓存和窗口更新。 | 同一测试文档能在图片与 Unicode 间即时切换，不残留旧图。 |
| 4. 验收与交接 | 执行第 7 节测试，交付可执行测试、最小配置示例及中文 README。 | 写明已测版本、运行命令、结果、未测项、限制和复现步骤。 |

README 应说明从空目录开始的安装方式和回滚步骤。给出本机 NvChad 集成差异、远端与客户端分别需要的依赖、可选组件、命令示例、SSH 与 tmux 排障方法。回滚时移除插件接入和附加回调，恢复原 `latex` 配置及原快捷键，无需改动任何 Markdown 文件。安装说明必须使用实际选用的实现，打开文档时不自动安装依赖。

## 7. 验收样例与完成条件

把以下内容保存为 `tests/fixtures/math.md`，另补充含不同缩进、超长行、折叠、快速编辑和异常输入的用例。

````markdown
# 数学与普通 Markdown

- [x] 一行两式 $x^2 + y^2 = z^2$ 与 $\alpha_i^2 \leq \beta$，后面仍有中文。
- 圆括号 \(\sqrt{x+1}\)，**粗体**、[链接](https://example.org) 和 `$raw$`。

$$E=mc^2$$

$$
\sum_{i=1}^{n} i = \frac{n(n+1)}{2}
$$

\[
\int_0^1 x^2 \, dx = \frac{1}{3}
\]

| 项目 | 值 |
| --- | --- |
| 变量 | $x_1$ |

价格 $5 和 $10，转义 \$x\$，未闭合 $abc

```latex
$do_not_render$
```
````

预期识别 **7 个公式**，其中列表内 3 个、独立块 3 个、表格内 1 个。代码、金额、转义和未闭合部分均不应渲染。比较启用前后的标题、复选框、链接、代码和表格。

| 测试 | 通过条件 |
| --- | --- |
| 本地 Kitty 与真实 SSH → 远端 Neovim | 两处 `auto` 在链路和依赖可用时都内嵌图片。远端无需本地共享路径或 `DISPLAY`。滚动、缩放、开关分屏后图片仍对齐，离开文件无残影。 |
| 无图形 SSH、仅有 Kitty 环境标志但不支持协议、查询超时或仅收到其他 ID 的回复 | 自动 Unicode，输入不卡顿，无乱码、空白或重复通知。无图形环境手动 `image` 能解释降级原因。 |
| SSH + tmux | 分别验证透传正常与受阻，前者显示图片，后者显示 Unicode。不修改会话配置。 |
| 命令和并发 | 支持图形时依次执行 `unicode → image → auto → status`。生成期间切回 Unicode、编辑或关闭文件，过期结果不覆盖新状态。两个文档的偏好独立。 |
| 模式和总开关 | 验证 Normal → Insert / Visual / Replace → Normal、光标进出公式、`<leader>tm`、`buf_toggle`、撤销和重做。关闭后不再出现公式装饰，重新开启只渲染一次。 |
| 故障与安全 | 缺 TeX 或外部转换器、进程超时时，常用公式仍有 Unicode。解析失败、未知宏和文件读写命令应保留源码，不产生外部副作用。 |
| 数据与回归 | 对未编辑的文件检查缓冲区文本、`modified`、撤销序号与保存字节。检查普通 Markdown、非 Markdown 文件不受影响。重复滚动同一内容能命中缓存，清理后资源不持续增长。 |

自动化测试至少包括公式范围和转换单元测试、无界面 Neovim 集成测试，以及成功、失败、超时和迟到响应的模拟。提供从项目根目录执行的命令。真实图像位置和 SSH 显示须在实际终端另验。若缺少可用的真实会话，完成其余测试，并在报告中明确标为未验证，附操作与预期结果。不能用环境变量模拟、生成 PNG 成功或无界面测试代替真实显示验收。
