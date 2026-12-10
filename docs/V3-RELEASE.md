# OmniFont v3.0.0 发布说明

发布日期：2026-12-10
构建产物：`dist/OmniFont-v3.0.0.zip`（74 文件，82 KB，md5 `dd748ffc4746a7be4925d30e4bcd6e23`）

---

## 更新日志

### 六层架构

| 层 | 目录 | 内容 |
|---|---|---|
| UI | `webroot/` | 字体库 / 槽位总览 / 工具 / 设置，4 tab |
| Core Engine | `core/` | deps（依赖检测）、error（错误码）、jstr（JSON 转义）、log（日志）、config（原子配置） |
| Font Engine | `font/` | engine（info/weight/glyphs/variable/faces/validate/coverage/format） |
| ROM Adapter | `adapters/roms/` | hyperos / miui / aosp / pixel / oneui / coloros / oxygenos / originos / flyme / generic |
| Mount Backend | `mount/` | backend（magic_mount / theme_copy / standalone_bind / unsupported）+ core/apply（事务化） |
| Safety Engine | `engine/boot-guard.sh` | check / start / verify / commit / late-check / rollback |

### 三种运行模式

| 模式 | 触发条件 | 行为 |
|---|---|---|
| A 原生挂载 | 管理器支持 magic mount（Magisk/KSU/Next/SukiSU/APatch） | 生成 `$MODDIR/system/fonts/*` 软链，交给管理器映射 |
| A' 主题链 | ROM 为 HyperOS / MIUI | 复制到 `/data/system/theme/fonts/`，修 `theme_webview` 软链 |
| B 独立挂载 | 显式创建 `config/standalone-enabled` 且全部前置检查通过 | `bind` 到 theme 目录（**实验性，默认关闭**） |
| C 安全管理 | A/A'/B 都不可用 | 不替换字体，字体库/扫描/分类/预览/诊断照常可用 |

### 修复的 v2.0.0 缺陷

| # | 缺陷 | 状态 |
|---|---|---|
| 1 | `customize.sh` 用 `$0` 取路径 | 修：`$MODDIR` 优先 → `$0` → `pwd` 三级兜底 |
| 2 | `exit 0` 中断父安装器 | 修：`return 0 2>/dev/null \|\| exit 0` |
| 3 | `chmod 0777` | 修：改 0755 |
| 4 | 先删旧挂载再建 | 修：mount/core 事务化（txn 记录 → 执行 → 验证 → 提交/回滚） |
| 5 | 中英文字体错误回退 | 修：`core-main` 角色，优先级 `cur > cjk > latin` |
| 6 | 靠文件大小判断字体类型 | 修：改用字形数量级 + name 族名 |
| 7 | TTF/OTF/TTC 混用 | 部分：minikin 按内容识别，未做逐格式实机验证 |
| 8 | TTC 只处理第 0 面 | 修：`font/engine.sh faces` 输出面数（实测 NotoSansCJK = 5） |
| 9 | 多分区扫描只挂 system/fonts | 部分：scanner 扫 8 分区，挂载仍以 system/fonts 为主 |
| 10 | 只查大小判断挂载成功 | 修：backend verify 检查软链有效性 / 目标大小 / 链指向 |
| 11 | SELinux 缺实际验证 | 部分：late-check 读 dmesg AVC；standalone_bind detect 检查 getenforce |
| 12 | WebUI 只依赖 `window.ksu.exec` | 修：多路径（ksu / kernelsu / ascend / ksuApi） |
| 13 | KSU Late-load 无适配 | 修：`detector boot-mode`，late-load 跳过 booting 标记 |
| 14 | update 缺完整性验证 | 部分：有 sha256 记录，无签名 |
| 15 | JSON 转义不完整 | 修：`core/jstr.sh` 全字符转义 |
| 16 | 字体瘦身无校验 | 部分：`font/engine validate` 可查表偏移 |
| 17 | 缺依赖检测 | 修：`core/deps.sh` 三档检测 |
| 18 | 卸载回滚不完整 | 修：恢复后读回验证 + 写日志 |

---

## 兼容矩阵

### Root 管理器

| 管理器 | 探测 | 挂载后端 | 等级 |
|---|---|---|---|
| KernelSU | `ksud -V` | magic_mount | **B**（结构适配 + 容器测试） |
| KernelSU-Next | `ksud -V` 含 next 或 `/data/adb/ksunext` | magic_mount | C（未实机） |
| SukiSU Ultra | `ksud -V` 含 sukisu 或 `/data/adb/sukisu` | magic_mount | C（未实机；用户设备即此，但 UI/挂载未验证） |
| Magisk | `/data/adb/magisk/magisk` | magic_mount | C（未实机） |
| APatch | `/data/adb/ap` 或 `apd` | magic_mount | C（未实机） |
| 未知 | 兜底 | unsupported（安全模式） | C |

### ROM

| ROM | 探测依据 | 策略 | 等级 |
|---|---|---|---|
| HyperOS | `ro.mi.os.version.name` | theme_copy | **B** |
| MIUI | `ro.miui.ui.version.name` | theme_copy | B |
| AOSP | 无厂商特征 | module-mount | B |
| Pixel | `ro.product.brand=google` | module-mount | C |
| One UI | `ro.build.version.oneui` | module-mount | C |
| ColorOS | `ro.build.version.oplusrom` | module-mount | C |
| OxygenOS | `ro.product.brand=oneplus` | module-mount | C |
| OriginOS | `ro.vivo.os.build.display.id` / brand=vivo/iqoo | module-mount | C |
| Flyme | `ro.build.display.id` 含 flyme | module-mount | C |
| 其他 | 兜底 | module-mount | C |

**等级定义**：A = 真机完整验证；B = 结构适配 + 自动化测试；C = 理论兼容，未实机。

---

## 测试报告

### 已通过（容器，`sh test/selftest.sh`）

```text
语法检查      全部脚本 sh -n 通过
JSON 输出     status / scanner / detector / adapter / deps
分类准确性    CarroisGothicSC→fallback、AndroidClock→clock、
              MiSansVF_Overlay→core-main、sans-serif 未误判 serif
字体引擎      info / validate / coverage（real TTF）
挂载后端      unsupported 安全模式、standalone_bind detect、theme_copy verify
Core Engine   deps / error / jstr / config（含路径穿越拦截）
ZIP 结构      sh test/verify-zip.sh（31 项）
```

### 未验证（必须真机）

1. HyperOS theme_copy 后 SystemUI 是否读取新字体
2. `cp` 到 theme 目录后 SELinux context 是否继承 `theme_data_file`
3. magic mount 的扫描时序（`$MODDIR/system/fonts` 是否在开机早期就存在）
4. boot-guard 回滚路径在真实 bootloop 中的行为
5. **WebUI 白屏**（用户实测：模块已装、webroot 完整、代码 DOM mock 通过，但真机白屏）

---

## 已知问题

1. **WebUI 白屏**（最优先）：容器 DOM mock 通过，真机仍白屏。需要真机现象（无按钮 / 白屏 / 报错）定位。
2. **容器 selftest 慢**：classifier 对 230 槽位逐个解析，全量约 10 秒。已加 `--full` 分级，默认只跑快项。
3. **standalone_bind 未验证**：B 模式默认关闭，`config/standalone-enabled` 才启用。
4. **update.sh 无签名**：只有 sha256 记录，可校验下载完整性，不能防篡改。

---

## 升级说明

从 v2.x 升级：`customize.sh` 会从旧模块目录与 vault 搬字体，配置保留。

回退到 v2.x：删除 `config/txn/`、`config/boot-state`、`config/webview-orig`，执行 `sh bin/omni.sh restore`。

---

## 目录变更

```text
新增  core/       deps error jstr log config
新增  font/       engine
新增  mount/      backend/{magic_mount,theme_copy,standalone_bind,unsupported}
                  core/apply
保留  engine/     detector adapter scanner xml-parser classifier planner
                  boot-guard mount-engine(薄封装)
保留  adapters/   managers/ roms/
保留  bin/        omni.sh + 工具
保留  webroot/    WebUI
```

---

## 第二轮审查修复（v3.0.0-r2）

### 第二批：独立挂载与多分区

| 文件 | 原始问题 | 修改方式 |
|---|---|---|
| `mount/backend/standalone_bind.sh` | 把主题字体路径当通用系统路径；SELinux Enforcing 直接判死、其余默认放行；无条件 umount | 重写：区分 theme / system_fonts 两类目标；SELinux 未知 → fail-closed；Enforcing + system_fonts → 判不可用；挂载所有权记录 `config/mount-owners`，只撤自己的 |
| `engine/planner.sh` | `dst` 一律 `/system/fonts/<slot>` | 改为 `$MODDIR/<partition>/fonts/<slot>` |
| `mount/backend/magic_mount.sh` | 所有槽位写进 `$MODDIR/system/fonts` | 按原始分区落盘，并清理旧分区里失效软链 |
| `engine/classifier.sh` | 全量 classify 12s，planner 每次重算 | tsv 模式加缓存（命中 0.02s）；coverage 去掉 name 表扫描 |

### 第三批：Font Engine

| 文件 | 原始问题 | 修改方式 |
|---|---|---|
| `font/engine.sh` | `_name_field` 漏传 nameID，family 恒为空 | 传 nameID=1，实测 `name:"Noto Serif"` |
| `font/engine.sh` | 无 cmap 检查 | 新增 `cmap` 子命令，读 cmap 表 format 4/12，info 输出 `cmapOk` |
| `core/deps.sh` | xxd/od/dd/iconv 被标可选 | 提到必需（font engine 依赖） |
| `engine/classifier.sh` | `*overlay*` 规则过宽 | 收窄到 `*_overlay.ttf` / `*misansvf.ttf` |

### 第四批：Core 统一与更新校验

| 文件 | 原始问题 | 修改方式 |
|---|---|---|
| `bin/omni.sh` | 自带一套 JSON 转义 | 统一调用 `core/jstr.sh` |
| `bin/update.sh` | sha256 只记录不比对 | 与 `config/update-expect.sha256` 比对；无摘要时明确标 `unverified`，不宣称通过 |
| `webroot/app.js` | 无桥接时笼统报「无法连接」 | 新增 `noBridge` 状态，显示「管理模式受限：无 Root 桥接」 |

### 仍未解决（如实记录）

1. **WebUI 白屏**：真机现象，容器无法复现。已加多桥接、无桥接降级提示，但白屏根因未定位。
2. **TTC 逐面 validate**：只做了面数读取（NotoSansCJK=5），未逐面校验表结构。
3. **多语言分类**：Arabic/Thai/Cyrillic 等仍归入 `fallback`（不替换），未细分 role。
4. **classifier 仍有大小门槛**：512KB 以下不解析字体内部，直接用 fallback。这是性能与准确性的折中，不是纯文件名分类。
5. **真机零验证**：所有挂载路径仍未在设备上跑过。

### 产物

```text
dist/OmniFont-v3.0.0.zip   87 KB   md5 9b270e7c88d42488c9ee6e5f8e7838eb
手机 /sdcard/Download/DSH-Go/omnifont/OmniFont-v3.0.0-r2.zip
commit 91e3ab7
```

---

## 第六批修复（v3.0.0-r3）

### 交付物

```text
dist/OmniFont-v3.0.0-r3.zip   78 文件 / 91954 B
MD5    090c18905077224c0ef901a4cd429f96
SHA256 ee2d15c94f89527e6ef3623028cf565e4e64a9128c583bf6426f82923faeba4d
commit 34065f1
```

### P0 修复

| 文件 | 原始缺陷 | 修改 |
|---|---|---|
| `mount/backend/magic_mount.sh` | 清理用 `grep "\t$b\t"`，槽位在第一列前面无 Tab，**刚生成的软链被立刻删掉**；verify/rollback 只处理 `$MODDIR/system/fonts` | 重写为暂存式：生成到 `.staging_<txn>/` → 逐槽位验证 → 全部成功才替换；清理用 awk 精确匹配第一列；verify 读事务记录遍历全部分区；rollback 只清登记过的槽位 |
| `engine/boot-guard.sh` | `verify` 里 `ok=1` 初始为成功，空挂载直接进 `mounted` | `ok=0` 初始失败；有事务记录交 magic_mount verify，有主题文件交 theme_copy verify；都不通过则回滚，不伪造 mounted |
| `mount/backend/theme_copy.sh` | 备份元数据不全；rollback 只有一处硬删 | 补 target_type/perm/uid/gid/context/sha256/link；rollback 按类型分支；context 还原失败写 problems |
| `engine/boot-guard.sh` `bin/restore.sh` | 各自硬删主题字体，不用备份 | 统一调用 `theme_copy.sh rollback` |

### P1 修复

| 文件 | 修改 |
|---|---|
| `mount/backend/standalone_bind.sh` | 拆出 `probe`（只检测）与 `global`（明确暂不支持，给出 SELinux 原因） |
| `bin/update.sh` | 无可信摘要时 fail-closed 拒绝自动安装（原为继续并标 unverified） |
| `test/verify-zip.sh` | 默认自动取 dist/ 最新 zip，打印路径/大小/MD5/SHA256/包内版本 |
| `bin/status.sh` | 五级状态 linkGenerated/mapped/visible/mounted/verified |

### 测试结果

| 测试 | 数量 | 结果 |
|---|---|---|
| selftest | 35 | 全通过 |
| verify-zip | 31 | 全通过 |
| 多分区回归（手工脚本） | 10 | 全通过 |
| Boot Guard 状态机（手工脚本） | 7 | 全通过 |

多分区回归覆盖：仅 system / system+product / 四分区 / 缩回单槽位 / 源文件不存在保留旧结构 / verify 缺失失败 / rollback。

Boot Guard 覆盖：空挂载回滚 / 无事务记录回滚 / 有效事务 mounted / 缺失槽位回滚 / commit 拒绝 booting / commit 拒绝 failed / mounted 可提交。

### 未解决

1. **WebUI 白屏**：仍未定位根因。需要真机 WebView 日志（`chrome://inspect` 或 `logcat | grep chromium`）。本轮未改 WebUI。
2. **真机零验证**：全部挂载路径未在设备上跑过。
3. **容器无 /data**：主题备份恢复的真实路径行为未测，只做了备份状态与幂等性。
4. **TTC 逐面 validate**：仍未实现。

---

## 第七批修复（v3.0.0-r4 字体引擎）

### 新增能力

| 子命令 | 说明 |
|---|---|
| `faces` | TTC 逐面验证，每面独立检查表目录/名称/字重/字形数，报告损坏面序号 |
| `unicode` | Unicode 覆盖统计，10 个 script 范围的百分比 |

### 原始缺陷

| 文件 | 问题 | 影响 |
|---|---|---|
| `font/engine.sh` | 只有 `ttc-faces` 读面数，无逐面验证 | 含损坏面的 TTC 被静默判为完全可用 |
| `font/engine.sh` | `_size()` 用 `stat -c %s` | 软链槽位返回链接本身大小（33B），`info.size` 与 `_validate` 越界检查全部基于错误值 |
| `font/engine.sh` | 无 cmap 码位覆盖统计 | 无法判断字体能覆盖哪些 script |
| `font/engine.sh` | case 里有两个 `faces)` 分支 | 旧的 `_faces` 抢占新的 `_faces_report` |

### 实测（容器真实字体）

```text
NotoSansCJK-Regular.ttc  faces=5
  [0] Noto Sans CJK JP / Regular w=400 tables=23 ok=True
  [1] Noto Sans CJK KR / Regular
  [2] Noto Sans CJK SC / Regular
  [3] Noto Sans CJK TC / Regular
  [4] Noto Sans CJK HK / Regular

NotoSansCJK-Regular.ttc  unicode fmt12 15284 组
  cjk 99% kana 98% hangul 99% latin 43%

NotoSerif-Regular.ttf    unicode fmt4 173 段
  latin 94% greek 88% cyrillic 100%

MiSansArabicVF.ttf       fvar wght:150-700(330)
MiSansArabicVF.ttf       size 159072（软链，修复前 33）
```

### 仍未完成

1. **TTC 的 fvar**：`fvar_axes` 不接受面偏移，对 TTC 只读第一个面的轴（实际 TTC 通常无 fvar）
2. **glyphs 溢出**：maxp 的 numGlyphs 是 u16，CJK 字体报 65535 并标 `glyphOverflow:1`，真实字形数需读 `maxp` 以外的表
3. **静态字体 `variable:1` 误报**：`is_variable` 只看 fvar 表存在，NotoSerif 被判可变（待确认是否真有 fvar）
