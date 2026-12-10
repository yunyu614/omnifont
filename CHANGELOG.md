# Changelog

## v3.0.0-r4 (2026-12-10)

### 修复
- **更新回滚不完整**：原来只备份 `module.prop` `*.sh` `bin` `webroot`，漏 core/engine/font/mount/adapters；且 `unzip -d $MODDIR` 直接覆盖非原子。现在改为事务式：staging 解压 → 校验 → 完整备份（7 个目录 + MANIFEST.txt）→ 切换 → verify，失败完整恢复。
- **字体大小读错**：`_size()` 用 `stat -c %s`，对软链接返回链接本身大小（33 字节）。系统字体槽位普遍是软链，导致 `info.size` 与 `_validate` 越界检查全部基于错误值。改 `stat -Lc %s`。
- **TTC 无逐面验证**：只有 `ttc-faces` 读面数。现在 `faces` 子命令逐面检查表目录、名称、字重、字形数，报告损坏面序号。
- **case 重复分支**：`faces)` 出现两次，旧的 `_faces` 抢占新的 `_faces_report`。
- **WebUI 无防白屏**：`$('#btnRefresh').onclick` 直接赋值，元素缺失会抛 TypeError 中断整个 IIFE。现在判空 + render 加 try/catch + 全局 error/unhandledrejection 捕获。

### 新增
- `font/engine.sh faces`：TTC 逐面验证
- `font/engine.sh unicode`：Unicode 覆盖统计（10 个 script 范围）
- `engine/adapter.sh capability`：管理器能力矩阵
- `webroot/diagnostics.html`：不依赖 app.js 的独立诊断页
- `config/update-pubkey.pem`：Ed25519 公钥
- `bin/update.sh status|recover`：更新事务查询与手动恢复

### 已知限制
- 设备无 openssl，签名校验在真机不可用（仅 SHA256 fail-closed）
- 切换过程 `rm -rf` + `cp -a` 非原子，中断需 `recover`
- WebUI 白屏根因未定位
- 全部挂载路径零真机验证
