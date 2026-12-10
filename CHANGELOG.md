# Changelog

## v4.1.0-rc.2 (2026-12-11) — Xiaomi Edition

### 产品方向
- 将产品范围收敛为 Xiaomi / Redmi 设备的 MIUI / HyperOS。
- 不再以 AOSP、Pixel、Samsung、ColorOS、OriginOS、Flyme 等非小米 ROM 为目标。
- Root 管理器兼容性与 ROM 兼容性分离，管理器识别不代表挂载已验证。

### 新增
- 新增只读小米设备 Profile：设备与系统属性、Root 管理器、metamodule、挂载命名空间、字体配置文件、字体目录和 FontManagerService 运行时配置。
- 新增结构化运行时字体候选分析，保留 family、weight、slant、路径和 TTC face index。\n- 新增仅限 Redmi K100PM / songyuan / HyperOS / Android 17 的实验性 systemless 覆盖后端：默认 Latin、zh fallback 和 NotoSansCJK TTC face 2/3；保留日文/韩文 face 0/1。\n- 实验性应用需显式确认，具有 Root/provider/runtime map/cmap/TTC 校验和恢复入口；其他设备或未知映射 fail-closed。
- WebUI 增加小米 Profile 和覆盖候选分析入口。
- 新增 Xiaomi Edition 架构、边界和发布验收说明。

### 保留
- v4.0.0-rc.2 字体库、字体解析、运行时配置读取、开机探针、事务锁、备份恢复和 WebUI 性能优化。

### 明确限制
- HyperOS / MIUI 当前既有 theme-copy 仍是主题字体单入口。
- 完整 FontManager family / fallback / 多字重 / TTC face 保留替换后端尚未通过设备级验证。
- 各 Root 管理器的启动挂载时序和真机稳定性仍需实测。
- 本候选版不得标记为已实现完整小米全局字体覆盖。

## v4.0.0-rc.2 (2026-12-11)

- 首屏状态查询不再主动启动全量字体扫描；槽位分类延迟到用户进入槽位页。
- 扫描器新增 TSV 缓存与 schema 版本，分类流程复用一次扫描结果。
- 按真实路径区分跨分区同名字体，避免扫描合并时丢失槽位。
- WebUI 应用、回退、还原与开机挂载事务共用操作锁，重复操作快速拒绝，避免并发改写配置和挂载状态。
- 新增运行时 FontManagerService 配置读取和开机阶段诊断探针。
