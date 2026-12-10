# Root 管理器生命周期差异与适配规则

## 已核对的官方规范

### Magisk

官方开发指南定义：
- `post-fs-data.sh` 在模块挂载前运行，属于阻塞阶段。
- `service.sh` 在 late_start 阶段运行，非阻塞，官方建议大多数启动工作放在此阶段。
- 模块的 `system/` 内容由 Magic Mount 处理；`skip_mount` 会跳过。
- 模块脚本应使用 `MODDIR=${0%/*}`，不应硬编码模块目录。
来源：https://magisk.readthedocs.io/en/latest/developers/guides.html

### KernelSU

官方模块指南定义：
- 支持 `post-fs-data.sh`、`post-mount.sh`、`service.sh`、`boot-completed.sh` 等入口。
- `post-mount.sh` 用于 OverlayFS 挂载之后的工作。
- 可用 `KSU=true` 识别 KSU 运行环境。
- 官方特别说明模块路径通过 `MODDIR` 获取，不应硬编码。
来源：https://kernelsu.org/guide/module.html

### APatch

官方 APM 指南定义：
- 支持 `post-fs-data.sh`、`post-mount.sh`、`service.sh`、`boot-completed.sh`。
- 可用 `APATCH=true` 识别 APatch。
- APatch 兼容模式下，生命周期回调的 superkey 参数可能是 `kernelsu`，不能仅凭兼容标志把管理器判定为 KSU。
- APatch 与 Magisk/KSU 的启动时序、模块挂载和 Lua APM 能力存在差异。
来源：https://apatch.dev/apm-guide

## OmniFont 适配策略

1. 统一功能层不得直接假设 `post-mount.sh` 在所有管理器上执行。
2. 每个 Manager Adapter 提供生命周期能力表，而不是只有一个 manager 名称。
3. Magisk 后端不得依赖 KSU 专属 OverlayFS 行为；KSU/APatch 后端也不得默认与 Magisk Magic Mount 完全等价。
4. 任何必须在 OverlayFS 后执行的动作，都要声明 `requires_post_mount=true`。当前管理器不支持或无法确认时，禁止执行该动作。
5. 安装脚本只做环境识别、目录创建、权限设置和安全预检，不在安装阶段改写系统字体。
6. post-fs-data 阶段保持极短、只做必须的早期准备；不得等待系统服务、不得调用可能导致 init 死锁的 setprop。
7. 常规诊断与状态汇总放在非阻塞 service / boot-completed 阶段；UI 查询走只读诊断命令。
8. APatch 环境标识优先于兼容层变量，以免兼容模式被误识别为 KSU。
9. 对未知管理器只开放 L0 只读诊断；不得尝试“兼容性猜测挂载”。

## 参考项目

- MMT Magisk Module Template：https://github.com/Webpage-gh/MMT-Magisk_Module_Template
  用于对照多管理器脚本入口与本地调试环境；不是官方规范。
- Maxikin：https://github.com/HittyGubby/maxikin
  用于研究 HyperOS/MIUI 多份 fonts XML 和 WebView 可见性；其声明的 KernelSU Next + Magic Mount-rs 前提不可外推到其他管理器。
- FontMM：https://github.com/YuleBest/FontMM
  用于参考字体槽位、字体裁剪和 UI/引擎分层；不直接复制代码。

## 明确不承诺的事项

“支持 Magisk / KernelSU / APatch”不是只要能安装 ZIP 就算支持。每个 manager × ROM × Android SDK 组合都要分别通过安装、启动阶段、挂载可见性、字体加载、回滚和卸载测试。

## OmniFont boot evidence snapshot

OmniFont now has a strictly read-only `boot-evidence` command and embeds the same snapshot in `profile-report` / `profile-bundle`. It records:

- Manager classification already established by the existing detector.
- Point-in-time `sys.boot_completed`, `dev.bootcomplete`, `init.svc.bootanim`, boot reason, boot mode, and SDK properties.
- Kernel boot ID, `/proc/uptime`, this process's mount namespace, current filtered mountinfo status, and detected metamodule marker.
- A documented lifecycle sequence for the detected manager.

The phase label is intentionally conservative: `boot-completed-property-observed`, `boot-animation-observed`, or `boot-phase-indeterminate`. It is a low-confidence property-derived estimate, not a record that a module hook ran. The lifecycle sequence is labeled `documented-sequence-only-not-execution-proof`. The collector does not install lifecycle hooks, create marker files, invoke services, inspect or execute third-party module scripts, mount anything, or alter font state.

### Lifecycle distinctions retained by the model

| Manager | Documented sequence represented | Important caveat |
|---|---|---|
| Magisk | `post-fs-data` before module mounts; `late_start service` later | Do not assume a Magisk `post-mount` module hook. |
| KernelSU | `post-fs-data`; optional metamodule `metamount.sh`; `post-mount`; `service`; `boot-completed` | `post-mount` visibility depends on the actual installed manager/metamodule path. |
| APatch | `post-fs-data`; `post-mount`; `late_start service`; `boot-completed` | APatch compatibility mode can expose KernelSU-compatible flags; manager identity remains separately detected. |

Run `sh cli.sh boot-evidence` from the extracted module directory to obtain the standalone snapshot. For the complete correlated report, use `sh cli.sh profile-bundle`. Neither command changes device state.

Official references:
- Magisk boot scripts: https://magisk.readthedocs.io/en/latest/developers/guides.html
- Magisk boot process: https://magisk.readthedocs.io/en/latest/developers/internaldetails.html
- KernelSU module boot scripts: https://kernelsu.org/guide/module.html
- KernelSU metamodule execution order: https://kernelsu.org/guide/metamodule.html
- APatch module lifecycle: https://apatch.dev/apm-guide
