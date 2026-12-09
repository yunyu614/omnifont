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
