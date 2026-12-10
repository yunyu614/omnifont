# OmniFont

> Android 全局字体管理模块｜多 Root 管理器适配｜跨分区字体分析｜WebUI｜事务备份与故障恢复

OmniFont 面向已取得 Root 权限的 Android 设备，提供字体扫描与元数据解析、ROM/Root 环境识别、字体应用计划、系统无损覆盖、备份恢复、启动保护和 WebUI 管理界面。项目以 POSIX Shell 为运行核心，目标是在可确认的环境中执行可验证、可回滚的字体管理操作。

## 当前版本与状态

**v4.0.0-rc.2 · Release Candidate（候选测试版）**

v4 正在进行架构验收。GitHub Actions 覆盖脚本语法、字体解析、挂载事务、备份恢复和 ZIP 结构检查；自动化测试不等于设备实测，也不证明 Android 已实际加载目标字体。请从 Actions 页面选择最新成功运行，不要使用 README 中的历史 Artifact 链接。

- 源码：[GitHub 仓库](https://github.com/yunyu614/omnifont)
- 当前修复分支：[fix/runtime-performance-coverage](https://github.com/yunyu614/omnifont/tree/fix/runtime-performance-coverage)
- 当前修复 PR：[Pull Request #3](https://github.com/yunyu614/omnifont/pull/3)
- 构建记录：[GitHub Actions](https://github.com/yunyu614/omnifont/actions)

## 核心功能

- **字体解析**：读取 TTF、OTF、TTC 字体名称、字重、字宽、字符映射和可变字体轴等元数据。
- **ROM 与分区识别**：检查 system、system_ext、product、vendor、odm 等常见字体目录和配置。
- **安全应用**：生成字体替换计划，执行字体与目标环境预检、内容校验和事务化应用。
- **备份恢复**：保存原始字体对象和指纹；恢复时避免覆盖无法确认归属的外部变更。
- **启动保护**：核验启动阶段挂载结果、SystemUI 稳定性和字体内容，异常时进入回滚流程。
- **WebUI**：提供字体库、状态、诊断和字体样本检查界面；支持只读查看 FontManagerService 运行时字体家族、路径、字重、斜体、TTC face index 与可变轴。
- **运行时证据**：优先区分系统服务配置、应用 Typeface 选择和实际字形渲染；前者不能冒充后两者。详见 [运行时字体映射说明](docs/V4-RUNTIME-FONT-MAP.md)。
- **开机字体探针**：默认关闭；显式启用后，在 post-mount、service commit 和 boot-completed 阶段采集限时、限量的 FontManagerService 路径摘要，帮助定位开机时序问题，不写入字体或系统配置。

## Root 管理器适配

| 管理器 | 代码适配 | 真机验证 |
|---|---|---|
| Magisk | 已有适配 | 待验证 |
| KernelSU | 已有适配 | 待验证 |
| KernelSU Next | 已有适配 | 待验证 |
| SukiSU Ultra | 已有适配 | 待验证 |
| APatch | 已有适配 | 待验证 |

管理器识别不代表挂载后端已在当前设备验证成功。检测冲突或无法确认能力时，程序应拒绝高风险应用，不应依据残留目录猜测管理器类型。

## ROM 适配

| ROM / 平台 | 当前状态 |
|---|---|
| HyperOS / MIUI | 实验性：当前仅验证主题字体单入口，不代表完整覆盖 system family、字重与 fallback；需按设备 profile 重构 |
| AOSP / Pixel | 有通用字体配置与模块挂载适配基础；需实机验证 |
| One UI、ColorOS、OxygenOS | 有识别与适配基础；需实机验证 |
| OriginOS、Flyme | 有识别与适配基础；需实机验证 |

ROM 识别、挂载点可见、文件内容一致和 Android 实际加载字体属于不同层级的证据。HyperOS/MIUI 当前 theme-copy 只验证主题字体链文件，不等于系统所有字体家族、字重、fallback 或第三方应用均已切换。项目不会把 CI 通过或目录存在描述为字体已生效。

## 安全原则

1. 先识别环境、检查字体并生成计划，再执行写入。
2. 备份或校验不完整时拒绝应用。
3. 优先通过暂存、校验和原子切换降低中断风险。
4. 恢复时核对指纹，不覆盖无法确认归属的外部文件。
5. 管理器识别冲突或挂载能力不明时采取 fail-closed 策略。
6. 自动化测试不能替代真机验证；候选包应先在可恢复环境中验证。

## 构建与安装

在仓库根目录执行 `bash pack.sh`，输出文件名由 `module/module.prop` 的 version 字段决定，例如 `dist/OmniFont-v4.0.0-rc.2.zip`。详细说明见 [BUILD.md](BUILD.md)。

下载 Actions Artifact 后，先解压外层 Artifact，再将内部的 `OmniFont-*.zip` 交给 Root 管理器安装。不要刷写外层 Artifact 压缩包。首次测试前保留原字体备份和模块恢复能力。

**真机验证状态：** Redmi K100PM / HyperOS / Android 17 的字体实际应用、重启持久性、主题字体链和回滚结果仍需设备实测。v4.0.0-rc.1 不是已完成跨设备认证的稳定版。

## 测试与反馈

CI 覆盖 Shell 语法、管理器与 ROM 检测、字体解析、挂载计划、多分区事务、预检、主题备份恢复、启动保护和 ZIP 结构检查。问题反馈请提供 Android/ROM 版本、Root 管理器版本、诊断报告、复现步骤和相关日志；分享前请删除设备序列号、账号等隐私信息。

## 许可证

仓库尚未明确声明开源许可证。未经项目所有者另行许可，不应默认允许再分发或二次发布。
