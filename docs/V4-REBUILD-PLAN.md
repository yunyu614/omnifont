# OmniFont v4 重构审计与实施基线

> 状态：重构分支基线；不是兼容性承诺，也不代表已完成真机验证。
> 分支：refactor/v4-architecture
> 审计对象：当前 main 的 Shell 引擎、HyperOS theme_copy、Boot Guard、WebUI 调用链，以及公开参考项目源码/文档。

## 1. 重构结论

OmniFont 当前最大问题不是单个脚本，而是把「字体文件处理、ROM 字体配置、挂载、开机事务、状态展示」混合在若干 Shell 脚本中。现有代码能检测部分文件状态，却不能可靠证明 Android 字体框架实际采用了目标字体。

v4 不应继续给现有 theme_copy 增加零散判断。应先建立可验证的状态机和 ROM Profile，再按 Profile 选择经过验证的后端。未验证的 ROM/路径必须明确降级为「仅管理，不应用」，不得返回成功。

## 2. 参考项目研究结果

### 2.1 FontMM — https://github.com/YuleBest/FontMM

已检查 README、DEVELOPMENT.md、仓库目录结构。

可借鉴：
- WebUI、模块端 Shell、构建工具、字体处理工具分层。
- 明确区分简体/繁体/西文/等宽/Emoji 槽位。
- 西文字体若包含 CJK，需要先裁剪，避免西文字体覆盖中文 fallback。
- 对可变字体、多字重采用显式映射，并有专门测试。
- ZIP 构建后回读校验、SHA256 清单、严格 CI。

限制：
- GPL-3.0。只借鉴公开设计思想，不复制其代码或资源。
- FontMM 当前文档主要面向 ColorOS 16+，不能将其方案直接认定为 HyperOS 兼容。

### 2.2 maxikin — https://github.com/HittyGubby/maxikin

已检查 README、generate.py、template/post-fs-data.sh。

可借鉴：
- 以设备实际 XML 为输入，而不是假设所有 HyperOS 使用同一份固定配置。
- 对 MIUI/HyperOS 多份字体配置分别处理。
- 明确考虑 System Server 与 WebView 看到的配置路径可能不同。
- 生成前检查目标配置、槽位和字体文件，产物按模块方式交付。

限制：
- 项目有明确的设备/Root/元模块前提，不能直接作为通用后端。
- 需要逐设备验证 XML 路径、挂载可见性、SELinux 和启动时序。

### 2.3 MagiskFonts / Open Fonts

参考：
- https://github.com/JingMatrix/MagiskFonts
- https://github.com/Magisk-Modules-Alt-Repo/open_fonts

可借鉴：
- 简单系统字体模块应尽量采用标准 systemless 目录映射。
- Open Fonts 主动缩小修改范围，只替换主字体，避免大范围替换造成兼容性问题。

### 2.4 Android / Magisk 规范

- Magisk 模块安装脚本的生命周期与执行环境必须遵守官方规范。
- Android 字体解析以字体配置和字体家族匹配为核心，不能把文件名相同或软链接存在当作生效证明。
- Android 版本升级可能改变配置文件入口；必须按 SDK/ROM Profile 分流。

## 3. 当前代码审查发现

### P0 — HyperOS 路径的成功语义不成立

当前 `module/mount/backend/theme_copy.sh`：
- 固定写入 `/data/system/theme/fonts/Roboto-Regular.ttf`。
- 固定把 WebView 字体软链接指向该文件。
- 把字体内部 PostScript name 改为 `MiSansVF`。
- verify 主要检查目标文件存在、软链接指向和 PostScript name。

问题：
1. 固定目标名和固定 PS name 是假设，不是从设备当前字体配置解析出来的事实。
2. 没有读取并解析设备当前的 HyperOS/MIUI 字体 XML，无法证明 `MiSansVF` 是当前系统实际引用的 family/face。
3. 文件层 verify 不等于 FontConfig/Minikin/SystemUI/WebView 已加载目标字体。
4. 备份逻辑需要验证「原文件不存在、普通文件、软链接、备份中断、重复应用、更新覆盖」所有分支；不能只以 meta.txt 存在作为完整备份凭据。

### P0 — Boot Guard 的生命周期需要重做

当前 post-fs-data、post-mount、service 都可能参与 verify/commit。不同 Root 管理器是否执行 post-mount 并不一致。现有状态文件和回滚逻辑分散，且回滚会同时调用多个 backend，存在跨后端误恢复风险。

v4 必须让每次应用有唯一 transaction ID，状态文件原子更新；事务中明确记录 backend、ROM profile、源字体哈希、目标清单、备份清单和阶段。恢复只允许回滚该事务实际修改过的对象。

### P1 — ROM/Manager 检测与真实能力混淆

检测到 KernelSU 不代表某个挂载机制必然可用；检测到 HyperOS 也不代表某一套 theme-copy 路径适用于当前版本。能力探测、Profile 匹配、后端可用性和真机验证状态必须分开显示。

### P1 — 字体引擎能力不足

需要建立独立 Font Engine：
- TTF/OTF/TTC 容器与 face 校验。
- name 表、PostScript name、family/subfamily、OS/2 weight、fvar/STAT。
- cmap 覆盖率及 CJK/Latin 角色识别。
- 可变字体和静态多字重的明确策略。
- 对西文字体 CJK 覆盖造成的 fallback 遮蔽进行检测。
- 导入/转换后 SHA256 与结构完整性验证。

不允许用文件大小、扩展名或单一 nameID 判断字体可用。

### P1 — WebUI 状态模型不完整

UI 必须展示后端返回的真实状态，不允许前端根据配置文件存在推导「已生效」。建议状态：
- idle
- selected
- validating
- prepared
- applying
- applied_pending_reboot
- mounted
- runtime_visible
- effective_unverified
- effective_verified（仅当有明确验证手段）
- failed
- rolled_back
- unsupported

### P1 — 测试覆盖不等于真机验证

CI 的 Shell 语法、模拟文件系统、ZIP 结构测试不能证明 Android 真机挂载成功。测试报告必须分开列出：
- 静态检查
- 单元/模拟测试
- ZIP 安装结构检查
- Root 管理器安装测试
- 真机开机测试
- SystemUI/Settings/WebView/第三方应用实际字体测试

未完成的项目标记 NOT TESTED，不得写成通过。

## 4. v4 目标架构

```
module/
  core/
    cli.sh                 唯一命令入口
    state.sh               状态机与原子状态文件
    transaction.sh         事务创建/提交/恢复
    config.sh              配置校验与原子读写
    log.sh                 统一结构化日志
    deps.sh                运行环境依赖探测

  font/
    inspect.sh             SFNT/TTC 基础解析
    validate.sh            文件结构与哈希校验
    metadata.sh            family/name/weight/axis
    coverage.sh            cmap/Unicode 覆盖
    match.sh               槽位和字体角色匹配
    transform/              受控转换工具

  profiles/
    android/
    hyperos/
    miui/
    aosp/
    coloros/
    oneui/
    generic/
    manifest.json          profile 能力、证据、限制

  backends/
    magisk_magic_mount.sh
    kernelsu_magic_mount.sh
    apatch_mount.sh
    theme_config_overlay.sh
    theme_copy_legacy.sh   仅作为明确标记的兼容/实验后端
    safe_mode.sh

  safety/
    backup.sh
    rollback.sh
    boot_guard.sh
    selinux.sh
    recovery.sh

  webroot/
    ...                    保留现有 UI，逐步改为状态机 API
```

## 5. 后端统一接口

每个 backend 必须实现：
- detect：只报告能力，不修改系统。
- inspect：读取目标设备真实配置并生成只读报告。
- prepare：生成变更计划与完整备份，不触碰生效目标。
- validate：检查计划、文件、冲突、权限、SELinux 与恢复路径。
- apply：原子执行变更。
- verify：分别报告文件层、配置层、挂载层验证结果。
- rollback：只恢复当前事务修改过的目标。
- cleanup：清理本事务临时文件。

任何阶段失败必须返回稳定错误码和事务 ID。不能通过 grep JSON 字符串判断成功；统一输出结构化 JSON 并校验字段。

## 6. HyperOS 专项策略

1. 首先只读采集设备真实信息：Android SDK、HyperOS build fingerprint、字体配置文件清单、关键 XML 哈希、字体目录、目标软链接、挂载信息、SELinux 状态。
2. 解析设备实际使用的 XML，建立 family → font file → weight/style → partition/path 的关系图。
3. 同时检查 system_server 与 WebView 读取的配置入口；无法证明两者一致时不得宣称全局生效。
4. 先生成 dry-run 计划，展示将修改的 XML、字体文件、挂载点、备份位置。
5. 只有 Profile 精确匹配且所有前置条件满足，才允许 apply。
6. 初期把 HyperOS 后端标记为 experimental，真机验证通过后再提升等级。
7. 不再默认把任意字体改名为固定 MiSansVF；必须依据真实 XML 和字体匹配规则生成映射。

## 7. 实施顺序

### Phase 0 — 冻结风险面
- 保留当前 main，不直接破坏现有分支。
- 新建重构分支。
- 禁止在未完成审计前自动发布或覆盖稳定 Release。
- 对现有用户数据、字体库、配置、备份做迁移兼容设计。

### Phase 1 — 可观测性与只读诊断
- 建立只读设备快照命令。
- 输出 ROM profile、Root 管理器、配置路径、文件哈希、软链接、挂载、SELinux、启动状态。
- 诊断命令不得修改系统。

### Phase 2 — 事务与安全恢复
- 新状态机、事务 ID、备份 manifest、原子提交。
- 恢复脚本独立于主引擎，损坏时仍可执行。
- 覆盖中断、重复执行、卸载、升级、回滚测试。

### Phase 3 — Font Engine
- 完成字体格式、元数据、覆盖率、字重、TTC face 的检测与测试。
- 不合格字体在应用前拒绝。

### Phase 4 — ROM Profile 与 Backend
- 先实现只读解析和 dry-run。
- 以 HyperOS 当前设备为首个目标，基于设备真实快照建立 profile。
- AOSP/其他 ROM 只有具备证据和测试矩阵后才启用。

### Phase 5 — WebUI
- 保留视觉框架，重构命令 API 与状态展示。
- 白屏、加载失败、桥接缺失必须显示错误与降级页。
- 页面不得自行推断应用成功。

### Phase 6 — CI 与发布
- ShellCheck/shfmt、单元测试、故障注入、ZIP 根目录验证、哈希校验。
- 安装包与 Actions Artifact 分离命名。
- 发布页只提供可直接安装的模块 ZIP。
- 每个 ROM/Root 组合列出验证等级。

## 8. 发布门禁

以下任一条件未满足，不发布为稳定版：
- ZIP 根目录结构通过检查。
- 所有脚本语法与静态检查通过。
- 事务中断故障注入测试通过。
- 首次安装、重复应用、字体切换、还原、卸载、升级路径通过模拟测试。
- HyperOS 首个目标设备完成至少一次真实安装、重启、字体检查、还原验证。
- 诊断报告能区分未应用、未挂载、未加载、未验证。
- 不把容器测试或 CI 通过描述为真机通过。

## 9. 本轮执行边界

本文件建立 v4 重构标准。接下来按 Phase 1 → 2 → 3 的顺序改造，不先重写 UI，不先增加 ROM 支持，不先扩大挂载范围。所有旧后端先保留为兼容/回滚路径，直到新后端完成设备验证。
