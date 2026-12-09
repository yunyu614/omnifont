# OmniFont

> 全局字体管家 · KernelSU 模块 + 独立 APK + WebUI 面板

基于 HyperOS 官方 overlay 挂载点实现的全局字体替换工具。不修改系统分区、不占用 `/system`、与主题商店同机制，随时切换、随时还原。

---

## 为什么不是又一个「字体替换模块」

市面上很多字体模块（包括 [custom-font-switcher](https://github.com/ayss2188/custom-font-switcher)）走的是 **magic mount 覆盖 `/system/fonts`** 的路子：

- 需要往模块里塞十几份重复字体，体积翻倍
- 与 Hybrid Mount 等挂载类模块争抢挂载点
- 换字体必须重刷模块、重启
- UI 只有一堆无意义的下拉框

OmniFont 直接利用 **HyperOS 自带的字体 overlay 链**：

```
/system/fonts/MiSansVF_Overlay.ttf
  └─> /data/system/fonts/theme_webview/Roboto-Regular.ttf
        └─> /data/system/theme/fonts/Roboto-Regular.ttf   ← 唯一真实文件
```

主题商店换字体就是替换链尾那一个文件。我们做同样的事，但加上了管理能力。

## 特性

| 能力 | 说明 |
|------|------|
| 真实槽位 | 扫描本机字体分级：core / extra / skip，不套固定清单 |
| 多槽位挂载 | overlay 链尾 + `/system/fonts` 直读槽位，覆盖硬编码路径 |
| 开机保护 | 连续启动失败自动撤回字体并禁用，不会变砖 |
| 原子切换 | 配置先写临时文件再 mv，失败保留原状态 |
| 独立 APK | 图形化管理：导入、预览、应用、还原 |
| 真字体预览 | 用 `Typeface.createFromFile` 渲染列表项，所见即所得 |
| 模块 WebUI | 在 KernelSU 管理器内直接管理，无需 APK |
| 即时生效 | 挂载后当前会话即生效，重启后全局 |
| 安全还原 | 自动备份原字体，卸载模块自动恢复 |
| 格式校验 | 魔数校验，拒绝非字体文件 |
| 零系统修改 | 不动 `/system`、不碰 `fonts.xml` |

## 安装

### 1. 安装模块

KernelSU / APatch 管理器 → 模块 → 从本地安装 → 选择 `OmniFont-v1.1.0.zip` → 重启。

### 2. 安装 APK（可选）

```bash
adb install OmniFont.apk
```

或直接点击 APK 安装。仅用于图形化管理，不装也能用 WebUI。

### 3. 导入字体

APK → 导入字体 → 选择 `.ttf` / `.otf` / `.ttc` 文件 → 选中 → 应用 → 重启。

字体文件同时会被复制到：

```
/data/adb/modules/omnifont/fonts/
```

也可以手动 `adb push` 到该目录。

## 槽位机制

不是所有字体文件都能换。`bin/slots.sh` 按本机实际情况分级：

```text
core   MiSansVF_Overlay.ttf        overlay 链首，中英文主路径
       Roboto-Regular.ttf          部分应用硬编码的拉丁槽位
extra  NotoSerifCJK-Regular.ttc    衬线体
       DroidSansMono.ttf           等宽体
skip   *Emoji* *Symbol* *Icon*     emoji 与图标字体，换了会变方块
       MiSans{Arabic,Thai,Korean…} 各语言专属 VF，换成中文字体该语言会崩
       Bebas* Coca* FZFW* …        装饰字体，系统字体样式选择器依赖
```

扩展名也参与匹配：TTF 字体不会挂到 `.ttc` 槽位（格式不同，系统会解析失败）。

## 目录结构

```
/data/adb/modules/omnifont/
├── module.prop
├── post-fs-data.sh          # 开机挂载
├── service.sh               # late_start 兜底
├── uninstall.sh             # 卸载清理 + 还原
├── customize.sh             # 安装初始化
├── bin/
│   ├── slots.sh             # 槽位扫描（分级）
│   ├── mount.sh             # 挂载执行层（开机与手动共用）
│   ├── status.sh            # 状态查询（JSON）
│   ├── apply.sh             # 应用字体
│   └── restore.sh           # 还原字体
├── fonts/                   # 字体库（用户放置）
├── config/current           # 当前生效字体名
├── backup/                  # 原字体备份
└── webroot/                 # WebUI 面板
```

## 命令行

```bash
# 查看可替换槽位
sh /data/adb/modules/omnifont/bin/slots.sh

# 查看状态
sh /data/adb/modules/omnifont/bin/status.sh

# 应用字体（文件名需在 fonts/ 下）
sh /data/adb/modules/omnifont/bin/apply.sh "MyFont.ttf"

# 还原
sh /data/adb/modules/omnifont/bin/restore.sh
```

## 构建

```bash
# 依赖：JDK 17、Android build-tools（aapt / zipalign / apksigner）、R8
./build.sh     # 构建 APK → dist/OmniFont.apk
./pack.sh      # 打包模块 → dist/OmniFont-v1.0.0.zip
```

`tools/android.jar` 与 `tools/r8.jar` 需自行从 Android SDK 获取。

## 兼容性

- 测试环境：Redmi K100 Pro Max（songyuan）/ HyperOS 4.0.9.0 / KernelSU 12000
- 依赖 HyperOS 的 `MiSansVF_Overlay.ttf` overlay 链；AOSP / 类原生 ROM 无此链，需改用 magic mount 方案（未适配）
- 与 Hybrid Mount、Zygisk Next、LSPosed 共存测试通过

## 已知限制

- 可变字体（VF）替换后字重变化可能不跟手，取决于字体本身是否含多轴
- 图标字体（Material Icons 等）不受影响，符合预期
- 部分系统应用使用独立字体缓存，需重启后完全生效

## 许可

MIT © [yunyu614](https://github.com/yunyu614)
