# OmniFont Xiaomi Edition

> 小米 / Redmi 专用字体管理模块｜MIUI / HyperOS｜多 Root 管理器适配｜字体库｜运行时字体诊断｜WebUI｜备份恢复

OmniFont Xiaomi Edition 面向小米与 Redmi 设备。项目不再以跨 ROM 通用字体模块为目标，只支持经过识别的 MIUI / HyperOS 环境；Root 管理器兼容性独立处理，不能把管理器识别结果当成挂载成功证明。

## 当前版本

**v4.1.0-rc.2 · Xiaomi Edition（候选测试版）**

本分支在 v4.0.0-rc.2 的字体库、字体解析、WebUI、事务锁、备份恢复、运行时 FontManagerService 读取和开机诊断基础上，增加小米专用设备 Profile、运行时 family/TTC 候选分析，以及一个严格限于 Redmi K100PM / songyuan / HyperOS / Android 17 的实验性 systemless 字体覆盖后端。

**重要：此版本仍是候选测试版，不是稳定版。** 默认 theme-copy 仍是主题字体单入口；新增的实验性 systemless 后端必须由用户在 WebUI 明确点击才会执行，并且只开放给经过识别的 K100PM / songyuan / HyperOS / Android 17 映射。它覆盖运行时 `sans-serif`、`zh` fallback 和 NotoSansCJK TTC 的中文 face 2/3，保留日文/韩文 face 0/1；简体和繁体中文 face 2/3 使用同一份选定 CJK 字体，因此不会保留原系统中 SC/TC 两套字形差异。字符覆盖率检查是粗筛，不等于无缺字保证。其他小米设备、系统版本、字体映射或 Root 挂载证据不匹配时会拒绝写入。该路径尚未经过你的真机验证。

## 产品范围

- 支持目标：Xiaomi、Redmi 手机和平板。
- 系统范围：MIUI、HyperOS。
- Root 管理器适配目标：Magisk、KernelSU、KernelSU Next、SukiSU Ultra、APatch。
- 不支持目标：AOSP / Pixel、Samsung One UI、OPPO / ColorOS、vivo / OriginOS、Flyme 及其他非小米 ROM。

未知小米系统版本进入只读诊断状态；非小米 ROM 不应执行字体应用。管理器检测成功只表示识别到管理器，不代表当前设备的挂载提供者、启动阶段和 SystemUI 字体路径已验证。

## 功能

- 字体库：导入、管理、字体信息检查。
- 字体解析：TTF / OTF / TTC 元数据、字重、字形和字符覆盖分析。
- 小米设备 Profile：设备型号、系统版本、配置文件、字体目录、Root 管理器、挂载命名空间。
- 运行时字体配置：只读采集 FontManagerService dump，优先于静态 XML 作为运行时证据。
- 覆盖候选分析：结构化列出 Latin、zh、zh-Hans、zh-Hant、日文和韩文运行时 family、字重、路径与 TTC face index。
- K100PM 实验性覆盖：明确确认后才会通过 systemless overlay 替换默认 Latin、zh fallback 和中文 TTC face 2/3；保留 face 0/1，支持恢复。
- 事务安全：操作锁、备份、回滚、开机守卫和诊断日志。
- WebUI：字体库、槽位、工具、设置、小米 Profile 和覆盖候选诊断。
- 开机探针：默认关闭；用户显式启用后才在启动阶段采集有限的 FontManagerService 摘要，并比对实验性覆盖的三个目标文件指纹，帮助确认挂载是否真正生效。

## Root 管理器兼容策略

| 管理器 | 识别/适配基础 | 真机状态 |
|---|---|---|
| Magisk | 已有适配代码 | 待逐版本验证 |
| KernelSU | 已有适配代码 | 待逐版本验证 |
| KernelSU Next | 已有适配代码 | 待逐版本验证 |
| SukiSU Ultra | 已有适配代码 | 待逐版本验证 |
| APatch | 已有适配代码 | 待逐版本验证 |

metamodule 存在、管理器接口可用或模块目录存在，都不能单独证明目标挂载已经进入系统服务使用的命名空间。

## 小米字体链路与安全边界

MIUI / HyperOS 不同系统版本可能具有不同字体配置。磁盘上的 `fonts.xml` 不一定等于 FontManagerService 当前运行时配置。TTC 文件可能被多个 fallback family 共享，并使用不同 face index；不能把单个 TTF 直接替换整个 TTC。

本机诊断应分别检查：

1. FontManagerService 运行时 family / fallback。
2. 静态 XML 配置和运行时配置差异。
3. 字体文件实际路径、文件指纹、字重、斜体和 TTC face index。
4. Root 管理器与 metamodule 的实际挂载证据。
5. 应用 Typeface 选择和真实字形渲染。

主题字体文件替换不等于 SystemUI 所有文本、中文 fallback、各字重和第三方应用全部切换。游戏自绘文字、应用内置字体等也不作无条件承诺。

## 小米诊断

WebUI「设置 / 字体覆盖范围」可执行：

- **生成小米设备 Profile**：只读采集系统、管理器、字体配置、字体目录和运行时字体配置。
- **分析字体覆盖候选**：生成只读建议。
- **应用实验性系统字体覆盖**：仅 K100PM / songyuan / HyperOS / Android 17，应用前检查字体格式、Latin/CJK cmap、TTC 面数、Root 管理器和挂载事务。
- **恢复实验性系统字体覆盖**：撤销本实验后端创建的三个 systemless 覆盖目标。

命令行也可执行：

```sh
sh module/core/xiaomi/profile.sh detect
sh module/core/xiaomi/profile.sh report
sh module/core/xiaomi/profile.sh plan
```

分享诊断报告前，请检查设备型号、构建指纹和路径等隐私信息。

## 构建与安装

在仓库根目录执行：

```sh
bash pack.sh
```

输出 ZIP 位于 `dist/`。下载 Actions Artifact 后，先解压外层 Artifact，再将内部的 `OmniFont-*.zip` 安装到 Root 管理器。首次测试前保留原字体备份，并确保可以从管理器禁用模块或进入救援模式。

## 发布门槛

稳定版必须完成小米设备上的安装、字体应用、重启持久性、SystemUI 稳定性、中文及多语言 fallback、TTC face 保留、字重表现、恢复和卸载测试。每种 Root 管理器均需独立验证。CI 通过不等于真机字体生效。

详细架构和当前限制见 [XIAOMI-EDITION.md](docs/XIAOMI-EDITION.md)。
