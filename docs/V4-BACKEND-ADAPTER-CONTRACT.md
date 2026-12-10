# v4 Backend / Manager Adapter 合约

## 分层

- Manager Adapter：回答模块管理器是谁、有哪些生命周期回调、系统覆盖由谁提供。
- ROM Profile：回答此 ROM/Android build 实际读取哪些字体配置和字体资源。
- Backend：执行特定机制的 plan/prepare/apply/verify/rollback。
- Font Engine：验证字体容器、face、family、weight、axes、cmap。
- Transaction：记录所有修改和恢复信息。

这五层不可互相代替。比如 KernelSU 被识别出来，并不代表系统字体覆盖已经可用；当前 KSU 文档明确说明修改 system 文件需要安装 metamodule，脚本/WebUI 等功能则不需要。

## 管理器差异（依据官方文档）

| Manager | 生命周期 | 系统覆盖机制 | 约束 |
|---|---|---|---|
| Magisk | post-fs-data、service | Magic Mount | post-fs-data 阻塞且在模块挂载前；常规工作放 service |
| KernelSU | post-fs-data、post-mount、service、boot-completed | 需要 metamodule 承担 system 目录挂载 | 不可假设安装了 metamodule；post-mount 只在对应阶段可用 |
| APatch | post_fs_data、post_mount、service、action（APM Lua） | 由其 OverlayFS/APM 环境决定 | 兼容模式的 superkey 可能为 kernelsu，不能据此误判为 KSU |

## 适配要求

1. 识别管理器只作为信息，不直接决定 backend。
2. 探测 metamodule/provider 的实际存在与状态；缺失时 system overlay backend 必须禁用。
3. 不创建全局 `/data/adb/service.d` 脚本，所有生命周期脚本封装在模块目录内。
4. post-fs-data 不执行长任务、不等待系统服务、不做字体拷贝。
5. 每个 manager adapter 提供生命周期支持表；不可用阶段必须明确标记。
6. APatch APM Lua 与 Shell 管理器模块入口分开实现，不把 Lua API 当成 Magisk/KSU Shell API。
7. 对同机多 Root 共存或管理器升级状态，若检测到冲突签名，返回 `manager=ambiguous` 并停止应用。

## 安全策略

所有 adapter 初始仅开放 detect/inspect。apply 需要 ROM Profile L3 证据、backend 验证、完整事务备份、回滚演练和 CI 故障注入通过。未知环境永远 fail-closed。
