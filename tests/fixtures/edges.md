---
title: "$metadata$"
---

# 边界与编辑

   $$\frac{a+b}{\sqrt{c}}$$

    $indented_code$

- 引用前 $x^2$
- $$
  \sum_{k=0}^{n} k
  $$

同一行 $x_1$、\(y^2\)、$z^3$。反斜杠奇偶 \$escaped\$ 与 \\$active$。

| 字段 | 式子 |
| --- | --- |
| 圆括号 | \(x_1\) |
| 美元 | $\alpha_i^2 \leq \beta$ |

<!-- $comment$ --> [链接](https://example.org/$address$) 和 `$code$`。

\[
\input{not-a-package}
\]

$\unknown{x}$ 与 $\sqrt{x}$，以及未配对的 $x

````markdown
```latex
$nested_code$
```
````

折叠下一块后移动，再展开。

$$
\int_0^1 x^2 \, dx
= \frac{1}{3}
$$

长行前缀与制表符	$x^2$，这里是连续中文，用于在分屏时触发折行和水平滚动。后面还有第二个公式 $\beta_i$，再往后仍然有文字。缩小窗口后也应该可以读到这一段的结尾以及 $\sqrt{a+b}$。
