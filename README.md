# OmniFont

> 全局字体管家 · KernelSU / Magisk / APatch 通用模块 · 自带 WebUI 面板

把任意 TTF / OTF / TTC 设成系统字体。不改系统分区、不装 APK、不绑定厂商，装完在管理器里点几下就行。

---

## 为什么不是又一个字体模块

大多数字体模块靠「把文件塞进 `system/fonts` 然后指望 magic mount」，遇到元模块（Hybrid Mount / meta-overlayfs）或某些 ROM 的自定义字体链就失效。

OmniFont 做两件事，互为兜底：

| 路径 | 作用 |
|------|------|
| **生成式挂载** | 把字体写进 `$MODDIR/system/fonts/<槽位名>`，交给管理器挂载。Magisk magic mount / KSU overlay / Hybrid Mount / APatch 都认这条 |
| **运行期 bind** | 管理器还没挂上时，直接 bind 到 `/system/fonts/`，保证当前会话立刻生效 |

两条路径都走标准接口，不写死任何厂商的私有目录。

## 兼容性

**管理器**

- KernelSU / KernelSU-Next
- Magisk
- APatch
- 以上任意一个 + 元模块（Hybrid Mount、meta-overlayfs）

**系统**

不绑定 ROM。槽位从本机 `/system/etc/fonts.xml`（及 `_ext` / `product` 变体）动态解析，HyperOS、OneUI、ColorOS、原生 AOSP 都能用。

**已验证环境**：Redmi K100 Pro Max / HyperOS 4.0.9.0 / KernelSU 12000 + Hybrid Mount 6.2.6

## 特性

| 能力 | 说明 |
|------|------|
| 槽位分级 | `core` 正文主字体 / `extra` 衬线等宽 / `skip` emoji·小语种·装饰字体 |
| 双挂载 | 生成式交给管理器 + bind 兜底，谁先到谁生效，不抢挂载点 |
| 开机保护 | 连续启动失败自动撤回字体，不会变砖 |
| 原子切换 | 配置先写临时文件再 mv，失败保留原状态 |
| WebUI 面板 | 模块内直接管理：切换、体检、拆包、更新、看日志 |
| 真实字体预览 | 列表里直接渲染字体本身，选之前能看一眼 |
| 中英文分开 | 中文一个字体、拉丁一个字体，各自独立 |
| 字体体检 | 解析 sfnt：家族名、字重、字形数、可变轴范围、表清单 |
| TTC 工具 | 拆包（31MB 的 CJK TTC 约 14 秒拆 5 个）/ 打包 |
| 字重写入 | 改 OS/2 表 `usWeightClass`，自动备份原文件 |
| 字体瘦身 | 表级精简（真实子集化需 fonttools，见下） |
| 在线更新 | GitHub + 镜像双源，SHA256 校验，失败保留原文件 |
| 冲突检测 | 扫出其他改字体的模块并告警 |
| 一键诊断 | 环境 / 配置 / 槽位 / 挂载 / 日志一次看全 |

## 槽位分级规则

不是所有字体都能换。`bin/slots.sh` 按本机实际情况分级：

```text
core   MiSansVF / MiSansLatinVF / Roboto / RobotoFlex / NotoSansCJK …
       正文走的主字体，换这些才真正「全局生效」

extra  NotoSerif-* / DroidSansMono
       衬线体与等宽体，可选

skip   *Emoji* *Symbol* *Icon*          换了会变方块
       NotoSansAdlam / NotoSansAhom …   100+ 个小语种 fallback
       MiSansArabicVF / MiSansThaiVF …  语言专属，换了该语言会崩
       Bebas / Coca / FZFW / Carrois …  装饰字体，系统字体选择器依赖
```

扩展名也参与匹配：TTF 不会挂到 `.ttc` 槽位（格式不同，系统解析会失败）。

本机实测：候选字体 227 个，最终只保留 5 个 core + 5 个 extra，跳过 209 个。

## 安装

1. 管理器 → 模块 → 从本地安装 → 选 `OmniFont-v2.0.0.zip`
2. 重启
3. 管理器里打开模块 → 点右下角 WebUI 图标
4. 把字体文件放进 `/data/adb/modules/omnifont/fonts/`
5. 刷新 → 选中 → 应用 → 重启

## 中英文分开

中文和拉丁是两套槽位，可以各用一个字体：

```bash
sh bin/omni.sh apply "LXGWWenKai.ttf" cjk     # 只换中文
sh bin/omni.sh apply "Inter-Regular.ttf" latin # 只换拉丁
sh bin/omni.sh apply "MyFont.ttf"              # 全局（清掉分开配置）
sh bin/omni.sh clear-split                     # 取消分开
```

WebUI 里对应「设为中文 / 设为英文」两个按钮。

槽位归属判断：名字含 `CJK` / `SC` / `TC` / `JP` / `KR` 归中文，含 `Roboto` / `Latin` / `Serif` / `Mono` 归拉丁，判不出按体积（≥5MB 视为中文）。

## 字体预览

WebUI 列表里每项都用**字体本身**渲染预览文字，不是占位符。

实现：`status.sh` 在 `webroot/preview/` 下建 hash 命名的软链（零拷贝），前端用 `@font-face` 引用。WebView 若禁用了 file 访问，预览自动降级为系统字体，不影响其他功能。

## 可变字体

换 VF 字体时，字重能不能正常分档取决于字体本身：

```text
既有 wght 轴       → 系统按字重渲染，粗细正常
只有单一实例       → 粗体由系统合成（faux bold），观感略逊
```

WebUI 体检会读 `fvar` 表，直接告诉你轴范围：

```text
变体轴      wght:100-900(400) wdth:75-100(100) ital:0-1(0)
字重能力    多字重（可变轴）
```

## 瘦身的真实边界

`bin/slim.sh` 做的是**表级裁剪**：移除 `DSIG` / `hdmx` / `gasp` / `meta` 这类对渲染无用的表，激进模式再删 hinting（`fpgm` / `prep` / `cvt`）。

实测收益：**普通字体 0–1%**（DejaVu Sans Bold：708920 → 706116 B，省 0.4%）。

真正的体积压缩要靠**子集化**（按字符集删字形），需要 `pyftsubset`（fonttools）。模块内不依赖 Python，所以不做。想压体积请用外部工具：

```bash
pyftsubset MyFont.ttf --text-file=常用字.txt --output-file=MyFont-slim.ttf
```

## 目录结构

```
/data/adb/modules/omnifont/
├── module.prop
├── post-fs-data.sh          # 开机挂载 + bootloop 保护
├── service.sh               # late_start 兜底
├── uninstall.sh             # 卸载清理
├── customize.sh             # 安装初始化
├── bin/
│   ├── omni.sh              # 统一命令入口
│   ├── slots.sh             # 槽位扫描（跨 ROM）
│   ├── mount.sh             # 挂载执行层（双路径）
│   ├── env.sh               # 管理器 / 元模块 / ROM 探测
│   ├── lib-sfnt.sh          # sfnt 解析库
│   ├── ttc.sh               # TTC 拆包 / 打包
│   ├── slim.sh              # 字体瘦身（表级）
│   ├── update.sh            # 在线更新
│   ├── status.sh            # 状态
│   ├── apply.sh             # 应用
│   └── restore.sh           # 还原
├── fonts/                   # 字体库（用户放这里）
├── system/fonts/            # 生成式挂载目录（自动维护）
├── config/                  # current / level / 状态
└── webroot/                 # WebUI 面板
```

## 命令行

```bash
cd /data/adb/modules/omnifont

sh bin/omni.sh status                 # 状态（含管理器 / ROM / 槽位）
sh bin/omni.sh slots                  # 扫可替换槽位
sh bin/omni.sh apply "MyFont.ttf"     # 应用
sh bin/omni.sh restore                # 还原
sh bin/omni.sh inspect "MyFont.ttf"   # 字体体检
sh bin/omni.sh size                   # 体积 / 查重
sh bin/omni.sh ttc-split "Big.ttc"    # TTC 拆包
sh bin/omni.sh ttc-pack "a.ttf,b.ttf" # TTC 打包
sh bin/omni.sh set-weight "a.ttf" 500 # 改字重
sh bin/omni.sh update-check           # 检查更新
sh bin/omni.sh slim "a.ttf" safe      # 表级瘦身
sh bin/omni.sh hook-status            # Hook 状态
```

替换范围可调：

```bash
echo core > config/level   # 默认，只动正文主字体
echo all  > config/level   # 连衬线/等宽一起换
```

## 字体覆盖范围

换系统字体后，**大多数应用会跟着变**，因为它们最终都渲染成 `sans-serif` family：

```text
跟随   系统 UI（桌面 / 设置 / 通知 / 状态栏）
       微信 / QQ / 淘宝 / 京东 / 抖音 —— 正文文字
       浏览器 / 输入法 / 短信
       几乎所有标准 TextView 应用

不跟随 部分游戏（引擎自绘文字）
       定制阅读器（内置排版字体）
       少数工具类（把字体打包进 APK）
```

后一类应用不读系统字体配置，改不了。要覆盖它们需要 LSPosed Hook 模块，
但收益有限（少数应用）、成本较高（装 APK + 配作用域），本项目不提供。

## 构建

模块本身无需构建，`pack.sh` 只是把 `webui/` 同步进 `module/webroot/` 并打 zip：

```bash
./pack.sh    # → dist/OmniFont-v2.0.0.zip
```

## 已知限制

- 可变字体的字重分档取决于字体 `fvar` 轴，单一实例的字体会走系统伪粗体
- 瘦身只做表级裁剪，真实子集化需外部工具
- 部分系统应用自带字体缓存，重启后完全生效
- 一次只能应用一个字体（不区分中英文字重组合）

## 许可

MIT © [yunyu614](https://github.com/yunyu614)
