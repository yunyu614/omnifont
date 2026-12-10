# OmniFont v4 — Root 管理器与 ROM 兼容矩阵

本矩阵描述开发目标，不是当前已支持清单。检测到环境标识 ≠ 已验证可用。

## Root 管理器

| 管理器 | 计划适配 | 必须独立验证的差异 | 初始状态 |
|---|---|---|---|
| Magisk | 是 | magic mount 生命周期、模块目录、SELinux、启动脚本阶段 | 待验证 |
| KernelSU | 是 | OverlayFS / Magic Mount-rs、post-mount、WebUI bridge、卸载与更新行为 | 待验证 |
| KernelSU Next | 是 | 与上游 KSU 的功能差异、mount namespace、用户可见性 | 待验证 |
| APatch | 是 | AP 模块路径、启动阶段、挂载实现与策略 | 待验证 |
| KernelSU / Magisk 兼容分支 | 条件支持 | 必须通过运行时能力探测，不凭名称推断 | 待验证 |
| 其他 Root 环境 | 仅检测 | 无稳定模块生命周期契约时只允许只读诊断 | 不支持应用 |

## ROM / 系统

| ROM 家族 | 计划适配 | 首要检查对象 | 初始状态 |
|---|---|---|---|
| AOSP / Pixel 系 | 是 | fonts.xml、字体分区布局、FontConfig 入口 | 待验证 |
| Xiaomi HyperOS | 是 | miui_fonts / hyper_fonts 配置、system_server 与 WebView 可见性 | 实验性 |
| Xiaomi MIUI | 是 | MIUI 字体配置与主题字体路径 | 待验证 |
| ColorOS | 是 | OEM 字体 XML、OverlayFS / 分区路径 | 待验证 |
| OxygenOS | 是 | Android 基础配置与 OEM 差异 | 待验证 |
| One UI | 是 | Samsung 字体配置、资源覆盖与 Knox/SELinux 约束 | 待验证 |
| OriginOS | 是 | Vivo 字体配置与服务加载路径 | 待验证 |
| MagicOS / EMUI | 是 | Huawei 字体配置、主题服务及分区差异 | 待验证 |
| 其他 AOSP 衍生 ROM | 条件支持 | 只读解析后生成专属 Profile | 未知时禁用应用 |

## 兼容等级

- **L0 检测**：识别管理器、ROM、Android SDK；不修改系统。
- **L1 只读解析**：准确识别字体配置、目标路径和加载入口。
- **L2 模拟验证**：dry-run、冲突检测、备份/回滚故障注入通过。
- **L3 真机应用**：安装、应用、重启、实际界面字体检查、回滚均通过。
- **L4 持续兼容**：至少覆盖目标 ROM 版本更新与 Root 管理器更新回归。

只有 L3 才允许 UI 标记「该设备组合已验证生效」。L0-L2 一律不显示「已应用成功」。

## 设计规则

1. Manager Adapter 与 ROM Profile 正交组合；不得把某个 Root 管理器和某个 ROM 写成不可拆分的硬编码分支。
2. 每个 backend 声明所需能力：systemless overlay、bind mount、mount namespace 可见性、开机阶段、SELinux 要求。
3. Profile 必须带版本范围、证据文件哈希、适配器版本和验证等级。
4. 未知配置、未知字体 XML、未知挂载行为一律 fail-closed：只生成诊断，不写系统。
5. 不允许通过复制其他 ROM 的路径来“猜测兼容”。
