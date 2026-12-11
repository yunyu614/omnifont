# OmniFont｜K100PM / HyperOS 字体映射审计

**结论：修复了采集、解析、关联和写入门禁；尚未证明中文异常的最终根因，不开放真机写入。本轮没有在设备执行任何诊断或应用命令。**

## 已证实

- **GitHub 实时核对：**[PR #5](https://github.com/yunyu614/omnifont/pull/5) 仍为开放的 Draft；base `73f9472f4068860adf720f6de713c941671489b4`，HEAD `2a8bb33160b3e052fd9e464b3726c8c79b112b9a`。[CI 48732406570](https://github.com/yunyu614/omnifont/actions/runs/48732406570) 的成功结果对应同一 HEAD；本轮增量只做了本地验证，未提交、未推送。已有 `main` 工作树未切换、未更改。
- **历史真机记录（来自交接资料，未复测）：**该机的 OEM XML 声明简体 `zh-Hans` prepend `MiSansVF.ttf`，繁体/注音另有 `MiSansTCVF.ttf`；基础 XML 还声明简体 `MiSansVF.ttf`、通用 `zh` `MiSansL3.otf`、简体 Noto TTC face 2、繁体 face 3。`MiSansVF_Overlay.ttf` 指向主题 `Roboto-Regular.ttf`；WebView 也有自己的主题链接。链接和 XML 注释不证明原生 App 或 WebView 实际使用哪个 face。历史 `system_server` 观察到 KSU overlay 和文件可读，但不能据此判定文件已被替换或字形已被选中。
- **本地源码与回归夹具：**旧 Shell 扫描器漏掉合法多行节点，并可能把截断 XML 当有效证据。本轮改成有输入上限的 UTF-8 XML 1.0 扫描，覆盖两种 Android 根节点、namespace、多节点、axis、实体和 JSON 转义；坏文件整批拒绝，不把已解析部分冒充完整证据。Shell 行保留 XML 来源、行号、locale、PostScript 名、字重/样式、face、axis 及 operation；Shell 标签不是运行时排位。WebUI 使用的通用 bundle 也补采 Xiaomi OEM XML、HyperOS base/fallback 文件，并保留哈希与 XML 节点来源。
- **本地源码与回归夹具：**WebUI 只做保守候选关联：locale 精确命中或显式 language-script 后只增加 region（如 `zh-Hans` → `zh-Hans-CN`）；不把 `zh` 自动等同简体，不把命名的主题 overlay 算入 locale fallback，不按文件名合并 TTC face 2/3。静态同名同 face 的多个声明仍是候选，不选赢家。
- **本地源码与回归夹具：**已查实 `engine.sh` 的 `info`、`validate`、`faces` 入口。`validate` 和 `faces` 共享 TTC 容器、每面签名、目录与表边界检查；`faces` 的任一坏面导致顶层失败。SFNT 元数据读取拒绝越界表/名称记录；`fvar` 读取轴时检查版本、边界及范围并保留带符号小数。结构通过不等于字形兼容：`info`/`unicode` 不证明每个 TTC face 的实际 glyph，cmap 粗查不验证所有映射、变体 selector 或 shaping，`avar`/`gvar`/`STAT` 和 GSUB/GPOS 未做语义验证；name 依赖可用的 `iconv`，不保证设备返回全部语言记录。
- **写入门禁：**已识别的 K100PM（`songyuan`、`M098FE` 或明确机型名）即使 ROM/SDK 探测值缺失也进入专用拒写路径，不退回旧主题写入方案。`TARGET_MAP_INCOMPLETE` 保留；未修改字体、挂载、主题、缓存或系统进程。

## Android 17 公开源码：哪些 dump 能回答什么

以下是 AOSP `android-17.0.0_r2`，不是 Xiaomi framework 的实测或反编译。AOSP [SystemFonts.java](https://android.googlesource.com/platform/frameworks/base/+/android-17.0.0_r2/graphics/java/android/graphics/fonts/SystemFonts.java#60) 的标准入口使用 `font_fallback.xml`（另设 legacy `fonts.xml`）和 `/product/etc/fonts_customization.xml`，不是小米的 `mi_fonts_customization.xml`。[`buildSystemFallback`](https://android.googlesource.com/platform/frameworks/base/+/android-17.0.0_r2/graphics/java/android/graphics/fonts/SystemFonts.java#463) 先加入命名 family 链，再以 script 匹配把某条定制应用到第一个匹配的基础 family，按 prepend、replace（没有则保留原 family）、append 合入。这个 prepend 不是把字体放到所有 family 最前面。[Minikin FontCollection](https://android.googlesource.com/platform/frameworks/minikin/+/android-17.0.0_r2/libs/minikin/FontCollection.cpp#346) 评分考虑 primary coverage、字形/变体覆盖、locale、variant；[Locale::calcScoreFor](https://android.googlesource.com/platform/frameworks/minikin/+/android-17.0.0_r2/libs/minikin/Locale.cpp#480) 并非比较标签前缀。不应把本项目的字符串关联规则当作 Android 排序。

- [`cmd font dump` / `dumpsys font`](https://android.googlesource.com/platform/frameworks/base/+/android-17.0.0_r2/services/core/java/com/android/server/graphics/fonts/FontManagerShellCommand.java#351)：无 family 参数打印服务的 `FontConfig` 配置层；[`dumpsys font`](https://android.googlesource.com/platform/frameworks/base/+/android-17.0.0_r2/services/core/java/com/android/server/graphics/fonts/FontManagerService.java#459) 入口调用相同类型的全量输出。
- `cmd font dump sans-serif`：从服务 `FontConfig` 构建并打印指定 family 链，证据比 XML 更接近实际 fallback，仍不是单个 App 逐字形选择。
- [`cmd font status`](https://android.googlesource.com/platform/frameworks/base/+/android-17.0.0_r2/services/core/java/com/android/server/graphics/fonts/FontManagerShellCommand.java#632)：更新字体数量来自服务动态文件表，`0` 不能排除 Xiaomi 主题覆盖。

## 未知／阻断项

1. 缺该 HyperOS 构建的可比对完整原始输出，无法确认 Xiaomi 读哪一份 XML、同脚本冲突时的最终生效顺序、同名文件的实际路径与字体实例。最低成本的新设备证据是一份**同一时点、只读**快照：`cmd font dump` 与 `cmd font dump sans-serif` 原文、OEM/基础 XML 来源及哈希、`system_server` 视角对应文件的路径/哈希。前者和 XML 已有 `profile-bundle`，namespace 有既有 `mount-visibility.sh`；不需要再运行写入操作。不应把新的服务级快照当作逐字形证据。
2. 在当前工作区、附件和手机下载目录没有找到 `全字库正楷体.ttf` 或 `三极古拙楷书.ttf`。要定位这两款字体在目标 app 的差异，还需两份字体本体（用于比较实际 cmap/标点、face、轴、名字、shaping）和至少一组固定字符、语言、字重的只读渲染证据。浏览器视觉样本也不能代替 Android 原生 Typeface 的逐 glyph 证据。现阶段不能断定是可变字重映射、错误 TTC face、主题覆盖、标点 fallback 还是缓存导致。
3. 未得到完整 family/file/face/axis 映射及共用 consumer/回滚证据前，不写入、不建议安装此审计包来测试字体替换。

## 测试与产物

- 本地 shell/JS 语法检查；CI 对应 23 个 shell 集成脚本（包括 Xiaomi 解析、system_server、SFNT、预检、主题回滚、后端选择和安装预检），10 个 v4 Node 单测；XML 回归另用 BusyBox awk/tr/cmp 和 ShellCheck 验证。主题回滚用隔离夹具屏蔽宿主 `ls -Z` 标签，未验证真机 SELinux 恢复。
- 审计 ZIP：187032 字节，内置版本保持 `v4.1.0-rc.2`。ZIP 检查 60/60，额外比对修改文件内容、启动入口权限、空字体槽位、构建标记与无临时文件。
- SHA-256：`fff1e26c246334c3a0a50733b8c694724e6b50dad3da392bee8d1ca8a0b74220`。这是本地审计构建，不是正式 Release，也不代表设备字体应用成功。
