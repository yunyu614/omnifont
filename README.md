# OmniFont

> 全局字体替换引擎 · 跨 Root 管理器 · 跨 Android ROM · 自带 WebUI

把兼容的 TTF / OTF / TTC 字体设成系统字体。不改系统分区、不装 APK。

**版本：v3.0.0-r6**（跨分区状态核验与字体应用校验修复版）

## 仓库交付范围

- 本仓库当前包含 Root 模块、Shell 引擎和 WebUI，不包含独立 Android APK 的源码或 APK 构建工程。
- Root 管理器适配与 WebUI 桥接是两层能力：模块脚本有 Magisk / KernelSU / KernelSU-Next / SukiSU / APatch 适配；WebUI 需要管理器提供 `ksu.exec`、`kernelsu.exec`、`ascend.exec` 或 `ksuApi.exec` 桥接。没有桥接时页面会显示受限提示，仍可通过 Root Shell 使用命令行。
- HyperOS / MIUI 的“主题字体链已验证”只代表主题文件、字体内部名称和 WebView 链校验通过，不等同于已证明 SystemUI 实际绘制结果。


---

## 设计原则

1. **单一挂载来源**：扫描 → 分类 → 计划 → 挂载，四个环节解耦，WebUI 和开机脚本调同一套引擎。
2. **不假设管理器生命周期**：Magisk / KernelSU / KernelSU-Next / SukiSU / APatch 各有 adapter，不共用未验证的假设。
3. **不假设 ROM 字体链**：由 ROM adapter 选择经过验证的路径；HyperOS / MIUI 走主题字体链：只把主题目标文件、PostScript 名称与 `theme_webview` 链校验通过标记为“主题字体链已验证”，不宣称已验证 SystemUI 的实际绘制结果；其它 ROM 则核对系统分区映射内容。
4. **启动安全优先**：任何字体操作失败都不影响开机；连续失败自动回滚。
5. **不知道就不动**：未识别的管理器/ROM 走 Generic adapter，只做已验证的最小操作。

## 架构

```
engine/
  detector.sh      管理器 / ROM / 挂载能力探测
  adapter.sh       Adapter 调度（按 ID 分发）
  scanner.sh       跨分区字体扫描（保留真实绝对路径）
  xml-parser.sh    fonts.xml 解析（family → 文件引用）
  classifier.sh    槽位角色 / 风险分类
  planner.sh       生成挂载计划
  mount-engine.sh  原子执行（临时文件 → 校验 → 替换）
  boot-guard.sh    开机守卫（start / verify / commit / check / rollback）

adapters/
  managers/        magisk / kernelsu / ksunext / sukisu / apatch / generic
  roms/            hyperos / miui / aosp / pixel / oneui / coloros / oxygenos / originos / flyme / generic
```

### 开机流程

```
post-fs-data.sh
  ├─ boot-guard check    上次没提交 → 回滚（清生成目录、恢复 theme 链）
  ├─ boot-guard start    记录 boot_id + config_hash
  └─ mount-engine        按计划挂载

post-mount.sh（管理器 magic mount 之后）
  └─ boot-guard verify   校验挂载结果，失败立即回滚

service.sh
  └─ boot-guard commit   等 boot_completed + SystemUI 存活 → 标记成功
```

**救援逻辑**：`boot-guard check` 发现上次 `phase != committed`，直接回滚并禁用当前配置（`current` → `current.disabled`），用户下次开机一定能进系统。

## 槽位分类

扫描范围：`/system/fonts`、`/system_ext/fonts`、`/product/fonts`、`/vendor/fonts`、`/odm/fonts`、`/my_product/fonts`、`/my_stock/fonts`、`/mi_ext/fonts`。

分类依据（按可靠度）：

1. fonts.xml 的 `family` / `lang` 引用
2. 文件名特征（严格模式：`-SC.` 而非任意 `sc`）
3. 文件体积兜底

角色：`core-cjk` / `core-latin` / `emoji` / `mono` / `serif` / `symbol` / `icon` / `clock` / `fallback`

风险：`safe`（可自动替换）/ `low` / `medium` / `protected`（永不自动替换）

**默认保护**：emoji、symbol、icon、时钟字体、日韩及其他语言字体。

## 兼容性（如实标注）

| 平台 | 等级 | 说明 |
|---|---|---|
| HyperOS + KernelSU | **C** | 主题字体链代码已适配；本轮静态 CI 通过，但未做真实 SystemUI 渲染验证 |
| MIUI + KernelSU | **C** | 主题字体链代码已适配，未做真实设备验证 |
| AOSP + KernelSU | **C** | module-mount 代码已实现；当前 CI 未覆盖真实 Root 挂载行为 |
| AOSP + Magisk | **C** | 理论兼容，未实机 |
| Pixel | **C** | 仅探测 |
| OneUI / ColorOS / OxygenOS / OriginOS / Flyme | **C** | 独立 adapter + 探测规则，未实机 |
| APatch | **C** | 仅探测 |
| KernelSU-Next / SukiSU | **C** | adapter 分支存在，未实机 |

等级定义：

- **A**：真实设备完整验证
- **B**：结构适配 + 后端功能自动化测试通过（当前版本尚未达到）
- **C**：理论兼容，未实机验证

## 使用

1. 刷入 `OmniFont-v3.0.0-r5.zip`，重启
2. 把字体放进 `/data/adb/modules/omnifont/fonts/`
3. 打开模块 WebUI 或执行 `sh bin/omni.sh apply <字体名>`
4. 重启生效

## 命令

```sh
sh bin/omni.sh status        # 状态
sh bin/omni.sh scan          # 跨分区扫描
sh bin/omni.sh classify      # 槽位分类
sh bin/omni.sh plan          # 挂载计划
sh bin/omni.sh apply <字体>  # 应用
sh bin/omni.sh restore       # 恢复原字体
sh bin/omni.sh doctor        # 完整诊断
sh bin/omni.sh force-rollback # 强制回滚
```

## 故障恢复

如果开机后字体没生效或系统异常：

1. 关机，用文件管理器删除 `/data/adb/modules/omnifont/disable` 之外的一切不需要 —— 更简单的方法是创建 `disable` 空文件禁用模块
2. 或执行 `sh bin/omni.sh force-rollback`
3. 连续两次开机失败后，`boot-guard` 会自动回滚并禁用配置

## 更新日志

### v3.0.0-r5

- WebUI 首屏立即显示骨架屏；状态与字体库并行读取。
- 槽位全量分类延迟到用户打开「槽位」页时执行，避免启动阶段阻塞。
- HyperOS manual 模式加入 boot-guard 真文件校验，只有系统可见字体与模块字体逐字节一致才允许提交开机事务。
- 状态页改为按内容校验真实字体映射，不再仅凭文件大小或模块目录中的链接误判。
- 槽位状态只在系统实际可见字体与目标字体一致时显示「已生效」；重启后不再残留虚假的「待重启」。

### v2.1.0

- 重构为 engine + adapters 架构
- 新增 5 个管理器 adapter、7 个 ROM adapter
- 跨分区字体扫描（保留真实绝对路径）
- fonts.xml 解析（支持 `<axis/>` 嵌套标签）
- 槽位角色分类 + 风险分级
- 原子挂载（临时文件 → 校验 → 替换）
- boot-guard 开机守卫（boot_id + 健康检查 + 自动回滚）
- 新增 post-mount.sh
- 卸载恢复 theme_webview 链
- 修复 classifier 的两个误判：`CarroisGothicSC` 被当中文、`sans-serif` 被当衬线

### v2.0.0

- 去掉管理 APK
- 多槽位扫描
- WebUI 重做

## 许可

见 LICENSE（如有）。
