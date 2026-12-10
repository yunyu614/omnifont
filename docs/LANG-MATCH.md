# 槽位语言匹配（v3.0.0-r4）

## 为什么需要

`fonts.xml` 里 sans-serif 家族第一位的槽位（`Roboto-Regular.ttf` 等）是西文入口。
中文字体自带西文字形，占用这个槽位会把系统西文整体换成中文字体的西文设计。

FontMM 在 `apply.sh` 里用注释明确记录了这个问题（issue #6）：

```
# 注意: SysFont-Regular.ttf 是 fonts.xml 中 sans-serif 家族第一位的默认字体,
# 作为西文槽位处理 (中文字体自带西文字形, 若同时占用该槽位会覆盖西文字体, issue #6)
```

## 修复前

`engine/planner.sh` 的源字体选择：

```sh
core-main)  src="$cur"; [ -n "$src" ] || src="$cjk"; [ -n "$src" ] || src="$latin" ;;
core-cjk)   src="$cjk"; [ -n "$src" ] || src="$cur" ;;
core-latin) src="$latin"; [ -n "$src" ] || src="$cur" ;;
```

三个分支都会回退到 `cur`，而 `cur` 可能是纯中文字体。
只设中文字体时，全部 11 个槽位（含 Roboto）都被写成中文字体。

## 修复后

新增 `engine/lang.sh`：按 cmap 的 latin/cjk 覆盖率判定字体语言。

| 覆盖率 | 判定 |
|---|---|
| latin ≥ 60 且 cjk ≥ 60 | `both` |
| cjk ≥ 60 且 latin < 60 | `cjk` |
| latin ≥ 60 且 cjk < 20 | `latin` |
| latin ≥ 20 或 cjk ≥ 20 | `min` |
| 其余 | `unknown` |

planner 的槽位选择加语言校验：

- `core-main` / `core-latin`：只接受 `latin` / `both`
- `core-cjk`：只接受 `cjk` / `both`
- 不匹配时 `src=""`，后续 `[ -n "$src" ] || continue` 跳过该槽位

## 实测

| 场景 | 修复前 | 修复后 |
|---|---|---|
| 只设中文字体 | 11 槽位（含 Roboto） | 2 槽位（仅 CJK） |
| 中英都设 | 11 槽位，全部用 cur | 2 CJK→中文字体，9 西文→拉丁字体 |

## 性能

`font/engine.sh unicode` 原来每组调 `u32`（xxd fork），扫 15284 组要 86 秒。
改为 `dd + od` 一次性 dump 后交 awk 解析，降到 0.45 秒（190 倍）。

`engine/lang.sh` 带缓存（key 为路径 md5 + mtime + size），命中 0.025 秒。

## 已知局限

1. **分类器盲区**：`NotoSerifTibetan-VF.ttf` 没有 cjk 匹配规则，走 `*)` 分支归为 `core-latin`。藏文不是西文，但至少不会覆盖西文槽位。
2. **缓存失效判据**：只认路径 md5 + mtime + size，文件内容变了但三者不变时命中旧值。
3. **both 字体**：中英都覆盖的字体（如思源黑体）在两个槽位都会用，这是预期行为。
