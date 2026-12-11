# Changelog

## 2026-12-11 — v4.1.0 正式版（K100PM 真机验证）

- 小米 / Redmi 的应用、回退、还原命令直接走主题字体精确替换后端，不再被旧挂载门禁静默拦截（修复“应用失败且后端无输出”）。
- 新增 `font/engine.sh uro`：按 cmap 实际字形统计汉字 / 英文 / 标点覆盖，缺字字体写入前拒绝。
- 应用前自动做覆盖门禁并记录认证；已应用状态下可直接切换字体。
- 回滚只恢复哈希等于 `applied.sha256` 的文件，第三方修改一律拒绝覆盖。
- 真机：Redmi K100 Pro Max / HyperOS 17（CP2A.260605.016），全字库正楷体与保护视力超清楷体均重启后正常。

## 2026-12-11 — SFNT/TTC 结构验证加固

- 修正字体引擎将 TTC 容器头误当成普通 SFNT face 解析的问题；info/weight/glyphs/variable/cmap 检查现在使用 face 0 的真实目录基址。
- validate 逐面检查 TTC face header、表目录边界和每张表的数据偏移，不再只验证文件开头的目录。
- cmap 结构检查遍历 encoding records，并验证 format 4/12 子表长度和边界；该检查只证明结构可读，不冒称目标字符均有有效 glyph。
- TTC 导入和应用预检先执行完整容器/面结构验证，再输出逐面报告。
- 新增合成 TTF/TTC fixtures，覆盖双 face TTC 与越界表偏移，并纳入 CI。

## 2026-12-11 — system_server 挂载可见性只读探针

- 新增 mount-visibility.sh，读取 system_server 的 PID、mount namespace、mountinfo 和进程视角下的字体文件。
- 对照模块 payload 与 system_server 可见字体的 SHA-256；无法访问 /proc/<pid>/root 时明确返回不可用证据，不将 Root shell 视角等同于 system_server 视角。
- 新增独立模拟测试并纳入 CI；该测试证明探针逻辑，不代替 K100PM 真机挂载验证。

## 2026-12-11 — K100PM 映射证据纠偏与安全锁定

- 根据候选 813 的较新报告记录当前 XML inventory：801 条记录中未发现 MiSansVF.ttf 或 MiSansVF_Overlay.ttf；同时补记 2026-12-10 历史 profile bundle 曾在 XML 中声明 MiSansVF / MiSansVF_Overlay，但同一时点 FontManager runtime 仍为 Roboto + NotoSansCJK face 2，证明静态 XML 与运行时解析不能混为一谈。
- MiSansL3.otf 在三个配置来源中均属于通用 zh fallback；zh-Hans 的 XML 与 FontManager 运行时候选均指向 NotoSansCJK-Regular.ttc face 2。
- 繁体中文使用 TTC face 3、韩文使用 face 1；日文 XML 声明 face 0，但当前运行时 dump 摘要没有明确给出 index。
- 明确区分测试 fixture 与实机证据：含 MiSansVF.ttf 的 XML fixture 仅用于验证解析器，不代表设备存在该文件。
- K100PM apply 继续 fail-closed，返回 TARGET_MAP_INCOMPLETE；不创建挂载事务、不写入字体。候选 739 已反馈显示异常，不作为可用方案。
- README 与 Xiaomi Edition 技术说明已按最新实机报告修正。完整字体文件解析、TTC 共享引用图和 system_server 挂载可见性仍未完成。

## 2026-12-11 — Xiaomi XML 映射只读分析器

- 新增 module/core/xiaomi/xml-map.sh，扫描 Android 字体 XML 的 family/lang、font 文件名、weight、style、variable-font axis 和 TTC index。
- profile.sh plan 同时输出 FontManager 运行时候选与 XML 声明清单，明确二者是独立证据，不把静态 XML 误当作运行时生效配置。
- 增加 K100PM XML fixture，覆盖 MiSansVF.ttf 多字重/wght 轴、MiSansL3.otf 通用回退、TTC face 2/3/1 和日文回退。该 fixture 是合成测试数据，不是实机映射证据。
- 扫描器只读，不修改 XML、字体文件或挂载；写入保持关闭。

## v4.1.0-rc.2 — Xiaomi Edition

### 产品方向
- 将产品范围收敛为 Xiaomi / Redmi 设备的 MIUI / HyperOS。
- Root 管理器兼容性与 ROM 兼容性分离；管理器识别不代表挂载已验证。

### 保留能力
- 字体库、TTF/OTF/TTC 基础解析、WebUI、事务锁、备份恢复、运行时 FontManagerService 读取和 opt-in 开机探针。
- Xiaomi 只读设备 Profile、XML family 清单和结构化候选报告。

### 当前限制
- K100PM 字体写入保持关闭；不发布可刷写的字体应用候选，直到映射、字体兼容性、挂载可见性和恢复测试通过。
- 各 Root 管理器的启动挂载时序和真机稳定性仍需逐项实测。
- CI 通过不代表真实字体已应用或渲染正确。

## v4.0.0-rc.2（历史）

- 首屏状态查询不再主动启动全量字体扫描；槽位分类延迟到用户进入槽位页。
- 扫描器新增 TSV 缓存与 schema 版本，分类流程复用一次扫描结果。
- 按真实路径区分跨分区同名字体，避免扫描合并时丢失槽位。
- WebUI 应用、回退、还原与开机挂载事务共用操作锁。
- 新增运行时 FontManagerService 配置读取和开机阶段诊断探针。