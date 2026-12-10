# 安全说明

## 更新链路

| 环节 | 现状 |
|---|---|
| ZIP 完整性 | 魔数 `PK` + 大小 > 1KB |
| SHA256 | **fail-closed**：无 `config/update-expect.sha256` 时拒绝安装 |
| Ed25519 签名 | 代码已实现，**设备无 openssl 时不可用** |
| 结构校验 | `_validate_stage` 检查 6 个必需目录 + 全部 `sh -n` |
| 失败恢复 | `_backup` + `_restore_from` + `recover` 子命令 |

**诚实结论**：真机更新链路当前只有 SHA256 保护，不具备防篡改能力。要启用签名需随模块打包静态 openssl 或等 toybox 支持 ed25519。

## 挂载链路

- 只写 `$MODDIR/<partition>/fonts/` 下的绝对软链，不 `mount --bind`、不 `chcon`、不 remount 系统分区
- 暂存式事务：`.staging_<txn>/` 生成 → 验证 → 替换，失败保留旧结构
- 事务记录 `config/mount-txn`，rollback 只清登记过的槽位
- SELinux 未知 → fail-closed

## 启动保护

- `booting` 状态在 post-fs-data 写入
- `verify` 失败 → 立即回滚 → 恢复上次可用配置
- `commit` 只接受 `mounted` 状态，拒绝 `booting` / `failed`
- 后端 verify 未通过时**不伪造 mounted**

## 已知风险

1. 更新切换非原子（`rm -rf` + `cp -a`），中断需手动 `recover`
2. 独立全局挂载（standalone_global）明确不支持
3. 所有挂载路径零真机验证
