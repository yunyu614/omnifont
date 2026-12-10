# 参考项目研究（v3.0.0-r4）

研究时间：2026-12-10。数据来源：GitHub API + 源码文件。**未克隆仓库，未安装运行，未做功能对照测试。**

## 1. Font Settings（yuzlyn/font-settings）

| 项 | 值 |
|---|---|
| 可访问 | 是 |
| 描述 | 自定义字体与 Emoji 模块，已适配 ColorOS 17 / Android 17 |
| 语言 | JavaScript |
| 更新 | 2026-12-04 |
| star | 23 |
| 许可证 | **GPL-3.0** |
| 结构 | `android/` `font-settings/` `webui/{src,tests,tools,build.mjs}` `build-font-setting.mjs` |

**可借鉴**：`webui/tests/` 有独立测试目录；`DESIGN-REVIEW.md` 说明有设计评审流程。

**不采用**：GPL-3.0 传染性，代码不可直接引用。

**缺陷**：README 37552 字节，信息密度低。

## 2. FontMM（YuleBest/FontMM）

| 项 | 值 |
|---|---|
| 可访问 | 是 |
| 语言 | TypeScript + Go + native(C++) |
| 更新 | 2026-12-03 |
| star | 127（本组最活跃） |
| 许可证 | **GPL-3.0** |
| 结构 | `src/{FONTS,META-INF,apply.sh,customize.sh,system,tools}` `native/src` `golang/{cmd,internal}` `web/` |

**关键实现（apply.sh 实读）**：

1. **槽位命名固定**：`SysSans-Hans-Regular.ttf`、`SysFont-Regular.ttf`、`SysFont-Myanmar.ttf`、`SysSans-Hant-Regular.ttf` 等
2. **多字重扩展**：`FontMM-Hans-100.ttf` … `900.ttf`，按需生成，400 复用 Regular
3. **`slot-modes.txt`**：`slot=single|multi` 配置，缺失默认 single
4. **`nearest_weight()`**：从可用字重挑最接近目标档位，注释说与 `golang/internal/wght/wght.go` 一致
5. **重要注释（issue #6）**：`SysFont-Regular.ttf` 是 fonts.xml 中 sans-serif 家族第一位，**必须作为西文槽位**——中文字体自带西文字形，同时占用会覆盖西文字体

**可借鉴**：
- 槽位名硬编码 + 配置覆盖的两层设计
- `nearest_weight` 的字重就近匹配思路
- 中文字体必须避开西文首位槽位（**OmniFont 的 planner 目前没做这个区分**）

**不采用**：GPL-3.0；Go + native 双编译链对 OmniFont 过重。

## 3. EvilFont（dedeadend/EvilFont）

| 项 | 值 |
|---|---|
| 语言 | Shell |
| 更新 | 2026-12-03 |
| star | 31 |
| 许可证 | **Apache-2.0**（最宽松的可借鉴项） |
| 结构 | `install.sh` `META-INF/` `fonts/` `emojis/` `module.prop` |

**关键实现（install.sh 实读）**：

- 标准 Magisk 安装器变量：`SKIPMOUNT` `PROPFILE` `POSTFSDATA` `LATESTARTSERVICE`
- **音量键交互安装**：`getevent -qlc 1` 读 `KEY_VOLUMEUP` / `KEY_VOLUMEDOWN`
- 字体列表：16 种阿拉伯/波斯字体 + 2 个 Emoji 版本
- 字体和 Emoji 独立选择

**可借鉴**：音量键交互模式（OmniFont 的 apply 已有类似设计）

**不采用**：单一 Magisk 安装器路径，不做多管理器能力探测。

## 4. Google Sans Flex Magisk（ethanm6）

| 项 | 值 |
|---|---|
| 语言 | Python |
| 更新 | 2026-10-22 |
| star | 5 |
| 许可证 | **NOASSERTION（不可用）** |

**可借鉴的概念**：描述提到"renamed to fix Gecko/Firefox"——字体内部名称影响 Firefox 识别。OmniFont 目前不改 name 表。

**不采用**：许可证不明，代码不可引用。

## 5. Inter Font Pack（kdrag0n）

| 项 | 值 |
|---|---|
| 语言 | Shell |
| 更新 | **2022-03-11（停更 4 年）** |
| star | 56 |
| 许可证 | MIT |

**不采用**：停更太久，Android 12+ 字体配置变化未跟进。

## 6. Font Manager Module（Magic-Mask-Repo）

| 项 | 值 |
|---|---|
| 语言 | None |
| 更新 | **2021-10-29（停更 5 年）** |
| star | 6 |
| 许可证 | NOASSERTION |
| 描述 | 空 |

**不采用**：基本废弃，无描述，无可读源码。

## 7. Android 官方规范

- Magisk 模块开发：https://github.com/topjohnwu/Magisk/blob/master/docs/guides.md
- KernelSU 模块开发：https://kernelsu.org/guide/module.html
- Android 字体配置：https://source.android.com/docs/core/fonts/custom-font-fallback

**本轮未访问**（时间限制）。已知要点：Android 12+ 用 `font_fallback.xml`，旧 `fonts.xml` 不能直接覆盖。

---

## 对 OmniFont 的具体结论

### 应该改的

1. **中文/西文槽位必须分开处理**（FontMM issue #6）。OmniFont 的 planner 目前把所有槽位一视同仁，中文字体可能占用 `Roboto-Regular.ttf` 这类西文首位槽位，导致西文被中文字体覆盖。
2. **字重就近匹配**：planner 应该在有 `wght` 轴或多字重时按 `nearest_weight` 逻辑选档，而不是直接用 Regular。

### 不能抄的

- Font Settings、FontMM 是 GPL-3.0，代码不可引用
- Google Sans Flex、Font Manager 是 NOASSERTION，完全不可用
- 只有 EvilFont（Apache-2.0）和 Inter Font Pack（MIT）在许可证上可借鉴，但前者架构简单，后者停更

### 本轮研究的局限

- 只看元数据和 2 个文件（FontMM apply.sh、EvilFont install.sh）
- 没看 Font Settings 的 webui/src、FontMM 的 native/src 和 golang/
- 没安装运行任何项目
- 没做行为对照
