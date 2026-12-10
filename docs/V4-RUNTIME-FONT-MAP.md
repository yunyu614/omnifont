# OmniFont v4：运行时字体映射与证据边界

## 目的

Android 运行时字体配置不一定等同于磁盘上的 `fonts.xml`。Android 版本、OEM ROM 和主题机制都可能让 FontManagerService 实际加载的 family、fallback、文件路径与静态 XML 存在差异。

因此，OmniFont 将 FontManagerService 的只读 dump 作为运行时配置证据；静态 XML 用于辅助解释和交叉比对，不应单独作为完整覆盖计划的唯一来源。

## 当前实现

- 通过只读 `cmd font dump` 获取 FontManagerService 当前配置；也支持测试时从指定文件读取 fixture。
- WebUI 使用精简的 `runtime-font-config` 命令，只返回运行时 dump，不额外传输整套 XML/库存报告；完整诊断仍由 `profile-bundle` 提供。
- 采集限制为最多 2 MiB，超过上限会明确标记为截断。
- WebUI「字体覆盖范围」区域提供「读取运行时字体配置」入口。
- 展示命名 family、fallback locale、字体路径、weight、slant、TTC face index 和 variation axes。
- 未识别或不可用的 dump 会显示 unavailable；这不代表系统没有运行时字体配置。
- 输出只描述服务配置，不推断任意应用当前选中的 Typeface。

## 证据分层

| 证据 | 能证明什么 | 不能证明什么 |
|---|---|---|
| 静态 XML | 磁盘配置文件声明了哪些 family/font | FontManagerService 一定按该文件加载 |
| FontManagerService dump | 采集时服务暴露的运行时 family 与字体条目 | 某个应用/文本实际选中的 Typeface |
| 进程 Typeface 观测 | 指定进程观测到的 Typeface 信息 | 所有应用或所有文本均相同 |
| 字形渲染样本 | 指定测试文本在指定环境中的渲染结果 | 未测试字符、应用或字重的表现 |

## 开机时序诊断

WebUI「字体覆盖范围」中新增开机诊断控制。探针默认关闭；用户显式启用后，下一次开机才会在 post-mount、service commit 和 boot-completed 阶段尝试读取 FontManagerService。每次最多等待 2 秒，仅保留 `sans-serif` 与中文 `zh` / `zh-Hans` / `zh-Hant` fallback 的路径摘要，过滤输出上限为 4 KiB，并记录摘要校验值。失败、超时或输出格式不识别均作为不可用证据记录。

使用方式：
1. 在 WebUI 的「字体覆盖范围」区域点击「启用开机诊断」。
2. 重启设备，等待系统启动完成。
3. 返回同一区域点击「查看开机记录」，比较不同阶段的路径摘要。
4. 诊断完成后点击「关闭诊断」。已有记录会保留，直到用户主动清除。

探针只读，不修改字体、XML、挂载或 FontManager 设置。它能帮助判断不同启动阶段服务配置是否变化，但不能证明文件字节内容、应用 Typeface 选择或最终字形渲染。记录保存在 `/data/adb/omnifont/boot-probe/`，包含 boot ID、时间、挂载命名空间等诊断信息；分享前请检查隐私信息。

## TTC 与可变字体约束

- TTC 路径可能被多个 fallback family 共用，但每个 family 指向不同 face index。
- 只替换整个 TTC 文件可能同时破坏其他语言的 face；不能把单个 TTF 直接当作整个 TTC 的等价替代。
- 运行时条目中的 TTC index 必须保留在诊断与映射结果中。
- Variation axes 与 weight/slant 是独立属性；只替换 Regular 文件不能自动证明粗体、斜体和可变轴均已覆盖。

## Redmi K100PM / HyperOS profile 的已知观察

用户提供的只读诊断快照中，运行时 dump 与静态 XML 有差异。运行时配置观察到：

- 命名 family `sans-serif` 指向 `/system/fonts/Roboto-Regular.ttf`。
- 默认语言 fallback `zh` 指向 `/system/fonts/MiSansL3.otf`。
- `zh-Hans`、`zh-Hant`、日文和韩文 fallback 条目使用 `/system/fonts/NotoSansCJK-Regular.ttc` 的不同 face index。

这只是该次采集时的服务配置快照，不代表每个应用实际使用这些条目，也不证明文件内容已经被替换。

## 当前功能边界

本次改动新增的是运行时配置读取、解析和 WebUI 诊断展示，不是 HyperOS 完整字体替换后端。现有 HyperOS/MIUI `theme-copy` 仍是主题字体单入口，不能标记为完整 FontManager family/fallback 覆盖。

在运行时目标映射、字体 cmap/字重/轴兼容性、TTC 处理、SELinux、挂载时序、备份恢复和 K100PM 真机回归完成前，不应自动写入这些运行时路径。未知格式、截断数据、无法匹配的 family 或 TTC index 必须 fail closed。
