# OmniFont v2.0.0 审计报告

审计基准：GitHub main `3735785`（v2.0.0 + 复制方案修正），并核对 `dist/OmniFont-v2.0.0.zip`（26 文件，109 KB）。
结论：ZIP 与仓库 module/ 一致，唯一正式构建来源为 `pack.sh`。但**架构层面存在系统性缺陷**，不能靠小修小补解决。

## P0 启动安全（必须修复）

| # | 位置 | 问题 | 原因 | 修复方案 |
|---|---|---|---|---|
| 1 | `post-fs-data.sh` | 只支持 HyperOS/MIUI 的 theme_webview 链 | 硬编码 `/data/system/theme/fonts` 与 `MiSansVF.ttf` | 抽出 ROM Adapter，按 ROM 选择挂载目标 |
| 2 | `post-fs-data.sh` | boot flag 只判断"文件是否存在"，不代表系统正常 | `sys.boot_completed=1` 时 SystemUI 可能已崩 | boot-guard 记录 boot_id + 健康检查（bootanim/system_server/SystemUI） |
| 3 | `service.sh` | 只等 `boot_completed`，不查 SystemUI | SystemUI 崩溃不影响 boot_completed | 增加 SystemUI 进程探测，失败则不提交健康记录 |
| 4 | 缺 `post-mount.sh` | 管理器 magic mount 后无校验环节 | 任务书要求 | 新增 post-mount.sh，做挂载结果验证 |
| 5 | `uninstall.sh` | 卸载不恢复 theme_webview 软链 | 只删了 config | 恢复 `webview-orig` 指向，清理生成的字体文件 |

## P1 挂载正确性

| # | 位置 | 问题 | 修复方案 |
|---|---|---|---|
| 6 | `bin/mount.sh` | 只读 `config/current`，`cjk`/`latin` 写了不生效 | mount-engine 支持三槽位（中文/拉丁/全局） |
| 7 | `bin/slots.sh` | 只扫 6 个 XML，无真实路径 | scanner 扫 system/system_ext/product/vendor/odm/my_product，保留绝对路径 |
| 8 | `bin/slots.sh` | 分类靠文件名正则（硬编码品牌） | classifier 结合 name 表/cmap/OS-2/槽位引用 |
| 9 | `bin/status.sh` | MOUNTED 只看软链指向，不验内容 | 校验文件 md5 与目标一致 |
| 10 | `bin/mount.sh` | 复制后不校验目标大小 | 复制后 stat 校验，失败回滚 |

## P2 管理器适配

| # | 位置 | 问题 | 修复方案 |
|---|---|---|---|
| 11 | `bin/env.sh` | 只查目录，KernelSU/Next/SukiSU 不分 | 按 ksud/sukisu 特征文件 + 版本号区分 |
| 12 | `bin/env.sh` | 无挂载能力检测 | 检测 magic mount / overlayfs / tmpfs 能力 |
| 13 | 整体 | 无 Manager Adapter 层 | 新增 adapters/managers/ |

## P3 ROM 适配

| # | 位置 | 问题 | 修复方案 |
|---|---|---|---|
| 14 | `bin/env.sh` | ROM 只返回字符串 | 新增 adapters/roms/，按 ROM 提供字体目录与链规则 |
| 15 | `post-fs-data.sh` | 非 HyperOS 设备无 theme_webview，字体静默不生效 | AOSP/其他 ROM 走 `/system/fonts` 原生模块挂载 |

## P4 功能完整度

| # | 位置 | 问题 |
|---|---|---|
| 16 | 整体 | 无字体角色体系（主字体/fallback/emoji/mono/serif 未分层） |
| 17 | WebUI | 无槽位详情（分区/用途/风险/生效状态） |
| 18 | 整体 | 无统一错误码与日志格式 |

## 兼容性声明（如实）

| 项目 | 等级 | 说明 |
|---|---|---|
| HyperOS + KernelSU | B | 结构适配完成，复制方案基于本机实测目录结构 |
| MIUI + KernelSU | B | 同 HyperOS 链，未实机 |
| AOSP + Magisk | C | 理论兼容，未验证 |
| Pixel + Magisk | C | 未验证 |
| OneUI/ColorOS/OxygenOS/OriginOS/Flyme | C | 仅探测逻辑，挂载规则未验证 |
| APatch | C | 仅探测，未验证 |
| KernelSU Next / SukiSU | C | 探测分支存在，未实机 |
