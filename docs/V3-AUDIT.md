# OmniFont v3.0 阶段 1 审计报告

审计时间：2026-12-10
审计基准：GitHub `8e0a177`（v2.1.0 + tag v2.1.0）
代码规模：Shell 2698 行 + WebUI（app.js 44 KB / style.css 15 KB / index.html 4 KB），59 个跟踪文件

---

## 一、当前架构实况

### 1.1 目录结构

```
module/
  module.prop              元数据（id/version/webui）
  customize.sh             安装初始化（极简：mkdir + chmod + 迁移旧字体）
  post-fs-data.sh          开机早期：boot-guard check/start + mount-engine
  post-mount.sh            管理器 magic mount 后：boot-guard verify
  service.sh               late_start：boot-guard commit（后台）
  uninstall.sh             卸载：恢复 theme 链 + 清理

  engine/                  引擎（8 个）
    detector.sh            管理器/ROM/挂载能力探测
    adapter.sh             Adapter 调度（manager/rom/strategy）
    scanner.sh             跨分区扫描（8 目录，带缓存）
    xml-parser.sh          fonts.xml 解析（剥 <axis/> 嵌套）
    classifier.sh          槽位分类（role/risk）+ tsv 模式
    planner.sh             挂载计划生成
    mount-engine.sh        挂载执行（theme-copy / module-mount 双策略）
    boot-guard.sh          开机守卫（check/start/verify/commit/late-check/rollback）

  adapters/
    managers/              magisk / kernelsu / ksunext / sukisu / apatch / generic
    roms/                  hyperos / miui / aosp / pixel / oneui / coloros /
                           oxygenos / originos / flyme / generic

  bin/                     命令入口（omni.sh 分发）+ 工具
    omni.sh                status/fonts/slots/apply/restore/scan/classify/plan/
                           doctor/slots-detail/force-rollback/ttc-*/set-weight/
                           update-*/log
    lib-sfnt.sh            SFNT 表解析
    ttc.sh                 TTC 拆分/打包
    slim.sh                字体瘦身
    update.sh              在线更新
    paths.sh / env.sh / mount.sh / restore.sh / slots.sh / status.sh
                           （后 6 个是薄封装，转调 engine）

  webroot/                 WebUI（4 tab：字体/槽位/工具/设置）

  fonts/ config/ backup/ system/fonts/
```

### 1.2 启动流程（当前）

```
[安装]
  customize.sh
    → MODDIR=${0%/*} 兜底 pwd
    → mkdir config/fonts/backup/system/fonts
    → chmod 0755 bin/engine/adapters、0644 module.prop、0777 fonts/config
    → 从 /data/adb/modules/omnifont/fonts 和 /data/adb/omnifont/vault/fonts 搬字体
    → exit 0

[开机 post-fs-data]
  post-fs-data.sh
    → boot-guard.sh check       上次 phase != committed → _rollback
    → boot-guard.sh start       写 phase=booting + boot_id + config_hash
    → mount-engine.sh           planner → 执行

[开机 post-mount（仅 Magisk/KSU/Next/SukiSU）]
  post-mount.sh
    → 等 /data/system + /system/fonts 就绪（60s）
    → boot-guard.sh verify      校验挂载结果，失败回滚

[开机 service]
  service.sh
    → 后台 boot-guard.sh commit
      → 等 boot_completed + SystemUI 存活（180s）
      → 成功：phase=committed，清 booting，写 boot-ok
      → 失败：保留 booting（下次开机回滚）
      → 成功后再挂 sleep 60 + late-check
        → SystemUI 消失 或 dmesg 有 font/theme 相关 AVC → 回滚
```

### 1.3 调用关系

```
omni.sh ──┬─→ status.sh ──→ engine/detector.sh, engine/adapter.sh, engine/classifier.sh
          ├─→ slots.sh ───→ engine/classifier.sh
          ├─→ mount.sh ───→ engine/mount-engine.sh ──→ engine/planner.sh ──→ engine/classifier.sh ──→ engine/scanner.sh
          ├─→ restore.sh
          ├─→ scan ───────→ engine/scanner.sh
          ├─→ classify ───→ engine/classifier.sh
          ├─→ plan ───────→ engine/planner.sh
          ├─→ slots-detail→ engine/classifier.sh + engine/planner.sh
          └─→ doctor ─────→ detector + adapter + boot-guard + planner

WebUI ──→ ksu.exec("sh ${OMNI} <cmd>") ──→ omni.sh
```

### 1.4 挂载策略（当前）

| ROM | strategy | 实现 |
|---|---|---|
| HyperOS / MIUI | `theme-copy` | `cp` 字体到 `/data/system/theme/fonts/Roboto-Regular.ttf`，`theme_webview/Roboto-Regular.ttf` 软链指过去 |
| 其他 | `module-mount` | 生成 `$MODDIR/system/fonts/<slot>` → `$MODDIR/fonts/<font>` 绝对软链，依赖管理器 magic mount |

---

## 二、v2.0.0 的 18 个缺陷逐条现状

| # | 缺陷 | 状态 | 证据 |
|---|---|---|---|
| 1 | `customize.sh` 用 `$0` 取模块路径 | ✅ 已修 | `MODDIR=${0%/*}` + `[ -d ] \|\| pwd` 双兜底 |
| 2 | `customize.sh` 的 `exit 0` 可能终止父安装器 | ⚠️ 待修 | 末尾仍 `exit 0`；KSU 用 `sh` 调用，实际风险低，但若被 `source` 会中断 |
| 3 | `chmod 0777` 权限 | ❌ 未修 | `customize.sh:15` `chmod 0777 "$MODDIR/fonts" "$MODDIR/config"` |
| 4 | `mount.sh` 先删除旧挂载 | ⚠️ 半修 | `mount-engine.sh:80` 改成「先清软链再建」，但仍是「删除→创建」两段式，非事务 |
| 5 | 中英文字体错误回退 | ✅ 已修 | `classifier` 新增 `core-main` 角色；`planner` 用 `cur > cjk > latin` 优先级 |
| 6 | 靠文件大小判断字体类型 | ❌ 未修 | `classifier.sh:99` `[ "$size" -ge 1048576 ]` 兜底 |
| 7 | TTF / OTF / TTC 混用 | ⚠️ 半修 | `planner.sh:82` 注释说明 minikin 按内容识别，但未做实际校验 |
| 8 | TTC 只处理第 0 个字体面 | ❌ 未修 | 无 TTC 面解析；`lib-sfnt.sh` 有 TTC 头解析但未接入挂载 |
| 9 | 多分区扫描但只挂 `system/fonts` | ❌ 未修 | `planner` 的 module-mount 只写 `$MODDIR/system/fonts` |
| 10 | 只查文件大小判断挂载成功 | ⚠️ 半修 | `status.sh` 检查软链指向 + 目标存在，未查内容 md5 |
| 11 | SELinux 上下文缺实际验证 | ❌ 未修 | 无任何 `ls -Z` / AVC 检查（late-check 只看 dmesg） |
| 12 | WebUI 只依赖 `window.ksu.exec` | ❌ 未修 | `app.js:12` `isKsu = () => typeof window.ksu !== 'undefined'` |
| 13 | KernelSU Late-load 缺生命周期适配 | ❌ 未修 | 无 late-load 分支 |
| 14 | `update.sh` 缺可信完整性验证 | ⚠️ 半修 | 有 `sha256sum` 记录，无签名/白名单 |
| 15 | JSON 输出转义不完整 | ⚠️ 半修 | `jstr` 处理了 `\` `"` `\t` `\n`，未处理控制字符 |
| 16 | 字体瘦身后缺完整校验 | ❌ 未修 | `slim.sh` 无 md5/表完整性检查 |
| 17 | Shell 命令依赖缺检测 | ⚠️ 半修 | 仅局部 `command -v`，无统一依赖检查 |
| 18 | 卸载与回滚不完整 | ⚠️ 半修 | `uninstall.sh` 恢复 theme 链，未验证恢复结果 |

**统计**：已修 2 项，半修 7 项，未修 9 项。

---

## 三、v3.0 架构差距

### 3.1 六层对照

| 层 | 要求 | 当前 | 差距 |
|---|---|---|---|
| UI | 字体库/预览/体检/替换/分离/字重/槽位/管理器/ROM/挂载状态/诊断/备份 | webroot 4 tab 已覆盖 | **UI 白屏未解决**；缺「运行模式」「独立挂载可用性」显示 |
| Core Engine | 配置/任务队列/状态机/事务 ID/权限检查/错误码/日志/内部 API | 无 | **完全缺失**，配置散落在各脚本 |
| Font Engine | SFNT/name/cmap/OS-2/fvar/TTC 面/完整性 | `lib-sfnt.sh` 部分 | 缺 cmap 覆盖、字重映射、TTC 面选择 |
| ROM Adapter | 识别/扫描/配置解析/特殊规则 | 10 个 adapter | 只回答「目录/策略」，未解析字体族关系 |
| Mount Backend | 每管理器独立后端 + 统一接口 | 单文件 `mount-engine.sh` | **未拆分**，无 `detect/prepare/validate/apply/verify/rollback/cleanup` 接口 |
| Safety Engine | Boot Guard/验证/SELinux/备份/回滚/救援 | `boot-guard.sh` | 缺 SELinux 验证、事务 ID、配置版本 |

### 3.2 三模式对照

| 模式 | 要求 | 当前 |
|---|---|---|
| A 管理器原生挂载 | 按管理器分别适配 | ✅ 有（magic mount 走 `$MODDIR/system/fonts`） |
| B 独立挂载 | 自建 bind 后端 + 条件检查 | ❌ 无 |
| C 安全管理 | A/B 不可用仍可用全部管理功能 | ❌ 无（当前策略选择失败就静默不动） |

**关键问题**：当前 `mount-engine.sh` 只有 `theme-copy` 和 `module-mount` 两条路径，**没有模式 C 的降级概念**——如果 `$MODDIR/system/fonts` 不被管理器挂载，用户看到的只是「没生效」，而不是「当前环境不可挂载，原因 X」。

---

## 四、迁移方案

### 4.1 目标目录结构

```
module/
  core/                      Core Engine
    config.sh                配置读写（原子提交）
    state.sh                 状态机（discovered→selected→validated→prepared→applied→mounted→visible→effective）
    transaction.sh           事务 ID + 版本
    error.sh                 错误码表
    log.sh                   统一日志
    deps.sh                  依赖工具检测
    api.sh                   内部 API 统一入口

  font/                      Font Engine
    sfnt.sh                  SFNT 表目录解析（现有 lib-sfnt.sh 迁移）
    name.sh                  name 表
    cmap.sh                  字符覆盖
    weight.sh                字重/风格
    fvar.sh                  可变轴
    ttc.sh                   TTC 面解析与选择
    validate.sh              完整性校验（偏移/越界/损坏）
    match.sh                 槽位匹配（覆盖+字重+风格）

  rom/                       ROM Adapter（从 adapters/roms 迁移并增强）
    profile/                 每 ROM 一个 profile（扫描目录/配置/特殊规则）

  mount/                     Mount Backend
    backend/
      magisk.sh
      kernelsu.sh
      kernelsu_next.sh
      apatch.sh
      standalone_bind.sh
      unsupported.sh
    core/
      detect.sh
      prepare.sh
      validate.sh
      commit.sh
      verify.sh
      rollback.sh

  safety/                    Safety Engine
    boot_guard.sh
    selinux.sh
    backup.sh
    recover.sh

  bin/omni.sh                统一命令入口
  webroot/                   WebUI
```

### 4.2 阶段计划

| 阶段 | 内容 | 交付 |
|---|---|---|
| 1 | 审计（本报告） | ✅ 本文 |
| 2 | 修复安装器 / 配置存储 / 权限 / 备份 | 缺陷 1/2/3/15/17/18 |
| 3 | Manager Adapter + ROM Adapter 增强 | 缺陷 12/13 |
| 4 | Font Engine + 槽位扫描 | 缺陷 6/7/8/16 |
| 5 | Mount Backend 拆分 + 模式 A/B | 缺陷 4/9/10/11 |
| 6 | Boot Guard + 事务 + 回滚 | 缺陷 14 |
| 7 | WebUI 迁移 | UI 白屏修复 |
| 8 | 测试 + 打包 + 文档 | 兼容矩阵 + 测试报告 |

### 4.3 本轮（阶段 2）立即修

1. **缺陷 3**：`chmod 0777` → 目录 `0755`（root 拥有，无需 world-writable）
2. **缺陷 2**：`customize.sh` 的 `exit 0` 改为 `return 0` 兼容（若被 source）
3. **缺陷 17**：新增 `core/deps.sh` 统一检测 `unzip`/`md5sum`/`sha256sum`/`stat`/`readlink`/`awk`/`sed`/`grep`/`mktemp`/`dmesg`，缺失时降级并报错
4. **缺陷 15**：统一 `jstr`（处理 `\u0000-\u001f`）
5. **缺陷 18**：`uninstall.sh` 恢复后**验证**链指向，失败写日志
6. **缺陷 1** 补强：`customize.sh` 用 `MODDIR` 环境变量优先（管理器可能已设置）

---

## 五、尚存问题（阻塞项）

1. **UI 白屏**：容器 DOM mock 通过，真实 WebView 未知。**需要真机现象**（白屏 / 无按钮 / 报错）。
2. **真机零验证**：所有挂载路径（theme-copy 生效、SELinux 继承、magic mount 时序）均未在设备上确认。
3. **KSU 无元模块场景**：任务书特别要求测试，当前无法验证。

---

## 六、下一阶段计划

阶段 2：修复安装器、配置、权限、依赖检测、JSON 转义、卸载验证。完成后给出修改清单 + 测试结果。
