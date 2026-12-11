# Changelog

## 2026-12-11 — Xiaomi XML 映射只读分析器

- 新增 `module/core/xiaomi/xml-map.sh`，扫描 Android 字体 XML 的 family/lang、font 文件名、weight、style、variable-font axis 和 TTC index。
- `profile.sh plan` 同时输出 FontManager 运行时候选与 XML 声明清单，明确二者是独立证据，不把静态 XML 误当作运行时生效配置。
- 增加 K100PM XML fixture，覆盖 `MiSansVF.ttf` 多字重/ `wght` 轴、`MiSansL3.otf` 通用回退、TTC face 2/3/1 和日文回退。
- 扫描器只读，不修改 XML、字体文件或挂载；写入仍保持关闭。
- CI #792 通过 Shell 语法、XML family 映射测试及模块 ZIP 构建；真机运行时映射与渲染仍待验证。

## 2026-12-11 — K100PM 字体写入安全锁定

- 根据实机 `fonts.xml` / `font_fallback.xml` 核对，简体中文主入口为带 `wght` 轴的 `MiSansVF.ttf`，`MiSansL3.otf` 仅为通用 `zh` 回退，另有 NotoSansCJK TTC face 2 回退。
- 旧候选只替换 `MiSansL3.otf`，不能代表完整简体中文全局替换；此前关于三目标覆盖的候选说明均由本条修正取代。
- K100PM 应用入口现在返回 `TARGET_MAP_INCOMPLETE`，并在创建 `current.txn` 前退出；不执行系统字体写入。
- 删除旧的不可达覆盖代码；WebUI 写入按钮禁用；README、Xiaomi Edition 文档和 PR 说明同步更新。
- 保留只读 Profile / 运行时候选分析及历史事务恢复入口。
- CI run #765 通过（Shell/JS 检查、Xiaomi 安全测试、模块 ZIP 构建与完整性校验）；不代表真机字体渲染验证。


## v4.1.0-rc.2 (2026-12-11) — Xiaomi Edition

### 产品方向
- 将产品范围收敛为 Xiaomi / Redmi 设备的 MIUI / HyperOS。
- 不再以 AOSP、Pixel、Samsung、ColorOS、OriginOS、Flyme 等非小米 ROM 为目标。
- Root 管理器兼容性与 ROM 兼容性分离，管理器识别不代表挂载已验证。

### 新增
- 新增只读小米设备 Profile：设备与系统属性、Root 管理器、metamodule、挂载命名空间、字体配置文件、字体目录和 FontManagerService 运行时配置。
- 新增结构化运行时字体候选分析，保留 family、weight、slant、路径和 TTC face index。
- 新增仅限 Redmi K100PM / songyuan / HyperOS / Android 17 的实验性 systemless 覆盖后端：默认 Latin、zh fallback 和 NotoSansCJK TTC face 2/3；保留日文/韩文 face 0/1。
- 实验性应用需显式确认，具有 Root/provider/runtime map/cmap/TTC 校验和恢复入口；其他设备或未知映射 fail-closed。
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
