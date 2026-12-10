# Changelog

## v4.0.0-rc.2 (2026-12-11)

### 修复与改进
- 首屏状态查询不再主动启动全量字体扫描；槽位分类延迟到用户进入槽位页。
- 扫描器新增 TSV 缓存与 schema 版本，分类流程复用一次扫描结果。
- 按真实路径区分跨分区同名字体，避免扫描合并时丢失槽位。
- WebUI 应用、回退、还原与开机挂载事务共用操作锁，重复操作快速拒绝，避免并发改写配置和挂载状态。
- 覆盖范围报告改为显示当前 ROM 后端、计划目标数与验证边界；HyperOS/MIUI 明确标记为单入口实验性覆盖，不再宣传为完整系统覆盖。
- 新增操作锁、跨分区同名字体与扫描缓存回归测试。

### 尚未完成
- HyperOS/MIUI 的 profile 驱动多 family、多字重与 fallback 覆盖尚未实现，需基于目标设备真实配置建立 ROM profile。
- Android 运行时 Typeface 选择与应用内字形渲染仍需真机验证。



## v3.0.0-r6 (2026-12-10)

### 修复
- HyperOS/MIUI 主题字体后端不再忽略字体名称改写失败；必须验证 nameID=6 的 PostScript name 为 `MiSansVF` 才允许应用。
- 字体改名器拒绝直接修改 TTC 容器，避免把 TTC 头误当成 SFNT 表目录；主题后端通过现有 TTC 提取器取第 0 面后再改名。
- 主题字体应用后立即复核 WebView 链和字体身份；创建失败或验证失败时尝试回滚。
- 回滚时原始 WebView 节点不存在的情况，清除仍指向模块目标的模块创建链接。
- 状态查询覆盖 system/system_ext/product/vendor/odm/my_product/my_stock/mi_ext，不再只检查 system 分区。
- 槽位明细改用临时 TSV 文件传递映射，修复旧代码把字面量 `\\t`/`\\n` 当成真实分隔符的问题；状态键增加分区，避免跨分区同名字体冲突。
- `mounted` 必须同时满足所有生成槽位的系统可见映射和后端验证；HyperOS/MIUI 界面显示“主题字体链已验证”，不冒称已验证 SystemUI 实际绘制。
- Boot Guard、手动恢复和卸载流程统一调用 magic-mount rollback，清除 system_ext/product/vendor 等全部分区登记的模块软链，不再只删除 `system/`；挂载重建只删除指向 OmniFont 字体库的软链，保留用户/其它模块链接。
- 应用前快照 current/cjk/latin/previous/history，后端拒绝或执行失败时恢复旧配置，避免留下“配置已选中但实际未应用”的状态；回退操作也采用同样的配置快照。
- 应用与导入前运行字体结构校验（TTF/OTF 表偏移、TTC 逐面检查）；导入使用临时文件校验后原子提交，不能覆盖正在使用的字体。
- 字体库删除接口拒绝删除 current/cjk/latin 正在引用的字体。
- HyperOS/MIUI 单入口主题后端隐藏并拒绝 CJK/Latin 分离应用，避免 UI 提供后端不支持的操作。
- 安装/卸载路径识别管理器提供的 `MODPATH`，兼容未提供 `MODDIR` 的安装器。
- 在线更新增加独立早期恢复器：检测 `switching` 事务后先恢复程序目录；暂存校验覆盖全部核心目录和脚本，备份复制失败即拒绝切换。
- 在线更新版本比较支持 `v3.0.0-rN` 修订号；WebUI 启动刷新去重，防止 DOMContentLoaded 与 readyState 双入口并发。
- HyperOS manual 模式要求每一个手动覆盖字体都与 `/system/fonts` 对应文件一致，单个命中不能通过启动提交。

## v3.0.0-r5 (2026-12-10)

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


### 槽位语言匹配（本轮新增）

- **中文字体不再覆盖西文槽位**（对应 FontMM issue #6）。原来 planner 的三个分支都回退到 `cur`，`cur` 是纯中文字体时 11 个槽位（含 `Roboto-Regular.ttf`）全被写成中文字体。现在新增 `engine/lang.sh` 按 cmap 覆盖率判定语言，槽位只接受匹配的字体。
- **unicode 扫描 86s → 0.45s**（190 倍）。原来每组调 `u32`（xxd fork），15284 组太慢；改为 `dd + od` 一次性 dump 后交 awk 解析。
- **selftest 35 → 38 项**（新增 lang 判定 2 项 + unicode 性能 1 项）。

### 已知限制
- 设备无 openssl，签名校验在真机不可用（仅 SHA256 fail-closed）
- 切换过程 `rm -rf` + `cp -a` 非原子，中断需 `recover`
- WebUI 白屏根因未定位
- 全部挂载路径零真机验证
