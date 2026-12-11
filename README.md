# OmniFont Xiaomi Edition

> 小米 / Redmi 专用字体管理模块｜MIUI / HyperOS｜多 Root 管理器适配｜字体库｜运行时字体诊断｜WebUI｜备份恢复

OmniFont Xiaomi Edition 面向小米与 Redmi 设备。项目不再以跨 ROM 通用字体模块为目标，只支持经过识别的 MIUI / HyperOS 环境；Root 管理器兼容性独立处理，不能把管理器识别结果当成挂载成功证明。

## 当前版本

**v4.1.0-rc.2 · Xiaomi Edition（候选测试版）**

当前分支保留字体库、TTF/OTF/TTC 解析、WebUI、事务锁、备份恢复、FontManagerService 运行时读取和开机诊断，并新增小米设备 Profile、XML family 只读扫描和结构化候选报告。

**K100PM 字体写入目前保持关闭。** 候选 813（2026-12-11）的较新计划报告包含 801 条 XML font 记录，未发现 MiSansVF.ttf 或 MiSansVF_Overlay.ttf；MiSansL3.otf 是通用 zh fallback，zh-Hans 的 XML 与 FontManager 运行时候选均指向 NotoSansCJK-Regular.ttc face 2。繁体中文使用 face 3，韩文使用 face 1；日文 XML 声明 face 0，但运行时 dump 未提供明确 index。需要同时保留历史差异：2026-12-10 的 profile bundle 曾在 XML 中记录 sans-serif → MiSansVF_Overlay.ttf、zh-Hans → MiSansVF.ttf，但同一份 FontManager runtime dump 仍显示 sans-serif → Roboto-Regular.ttf、zh-Hans → NotoSansCJK-Regular.ttc face 2。两份报告是不同时间点，不能混用。详见 docs/K100PM-EVIDENCE-TIMELINE.md。

历史 profile bundle 确实记录过 MiSansVF XML 声明，但同一时点的 FontManager runtime dump 并未采用它；候选 813 是较新的不同状态。不能把历史 XML 声明当成当前活动映射。当前应用入口返回 TARGET_MAP_INCOMPLETE，不会创建挂载事务或写入系统字体。候选 739 已被实机反馈为显示异常，不应继续作为可用字体方案。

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
- 运行时字体配置：只读采集 FontManagerService dump。
- XML family 清单：只读列出语言标签、文件、字重、style、variable axis、TTC index、来源与行号。
- 覆盖候选分析：并列展示运行时 family 与 XML 声明；不将静态 XML 自动视为活动映射。
- K100PM 字体应用：当前安全锁定，返回 TARGET_MAP_INCOMPLETE；保留只读诊断与历史事务恢复。
- 事务安全：操作锁、备份、回滚、开机守卫和诊断日志。
- WebUI：字体库、工具、设置、小米 Profile 和覆盖候选诊断。
- 开机探针：默认关闭；用户显式启用后才在启动阶段采集有限的 FontManagerService 摘要。

## Root 管理器兼容策略

| 管理器 | 识别/适配基础 | 真机状态 |
|---|---|---|
| Magisk | 已有适配代码 | 待逐版本验证 |
| KernelSU | 已有适配代码 | 待逐版本验证 |
| KernelSU Next | 已有适配代码 | 待逐版本验证 |
| SukiSU Ultra | 已有适配代码 | 待逐版本验证 |
| APatch | 已有适配代码 | 待逐版本验证 |

metamodule 存在、管理器接口可用或模块目录存在，都不能单独证明目标挂载已经进入系统服务使用的命名空间。

## 字体链路与安全边界

MIUI / HyperOS 不同系统版本可能具有不同字体配置。磁盘上的 XML 不一定等于 FontManagerService 当前运行时配置。TTC 文件可能被多个 fallback family 共享，并使用不同 face index；不能把单个 TTF 直接替换整个 TTC。

开放写入前必须分别验证：

1. FontManagerService 运行时 family / fallback。
2. 静态 XML 配置与运行时配置的差异。
3. 字体文件实际路径、指纹、cmap、字重、斜体、variable axes 和 TTC face index。
4. 同一字体文件被多个 family 引用时的共享引用关系。
5. Root 管理器实际挂载提供者、启动时序，以及 system_server 命名空间中的可见结果。
6. 应用 Typeface 选择、系统界面和多语言真实字形渲染。
7. 失败回滚、重启持久性、模块禁用和卸载恢复。

主题字体文件替换不等于 SystemUI 所有文本、中文 fallback、各字重和第三方应用全部切换。游戏自绘文字、应用内置字体等也不作无条件承诺。

## 小米诊断

命令行：

```sh
sh module/core/xiaomi/profile.sh detect
sh module/core/xiaomi/profile.sh report
sh module/core/xiaomi/profile.sh plan
sh module/core/xiaomi/mount-visibility.sh
```

profile、plan 和 mount-visibility 均为只读操作。mount-visibility 从 system_server 进程视角读取挂载命名空间、mountinfo 和字体文件指纹，并与模块 payload 对比。K100PM 的 apply 是 fail-closed 安全门禁；restore 仅用于识别并恢复历史候选留下的匹配事务。分享诊断报告前，请检查设备型号、构建指纹和路径等隐私信息。

## 构建与安装

在仓库根目录执行：

```sh
bash pack.sh
```

输出 ZIP 位于 dist/。下载 Actions Artifact 后，先解压外层 Artifact，再将内部的 OmniFont-*.zip 安装到 Root 管理器。首次测试前保留原字体备份，并确保可以从管理器禁用模块或进入救援模式。

## 发布门槛

稳定版必须完成目标小米设备上的安装、字体应用、重启持久性、SystemUI 稳定性、中文及多语言 fallback、TTC face 保留、字重表现、恢复和卸载测试。每种 Root 管理器均需独立验证。CI 通过只代表自动化检查和打包通过，不等于真机字体生效。