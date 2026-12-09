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
| 字体体检 | 解析 sfnt：家族名、字重、字形数、是否可变、表清单 |
| TTC 工具 | 拆包（31MB 的 CJK TTC 约 14 秒拆 5 个）/ 打包 |
| 字重写入 | 改 OS/2 表 `usWeightClass`，自动备份原文件 |
| 在线更新 | GitHub + 镜像双源，SHA256 校验，失败保留原文件 |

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
sh bin/omni.sh hook-status            # Hook 状态
```

替换范围可调：

```bash
echo core > config/level   # 默认，只动正文主字体
echo all  > config/level   # 连衬线/等宽一起换
```

## 应用内字体（可选）

`app-hook/` 是配套的 LSPosed 模块，在目标应用内接管 `Typeface` 加载点，让自己画字的 App（微信、部分游戏）也跟随系统字体。

只接管文本字体，emoji / 图标 / 品牌字体一律放行。

```bash
./build-hook.sh   # → dist/OmniFont-Hook.apk
```

装好后在 LSPosed 里勾选要生效的应用。

## 构建

模块本身无需构建，`pack.sh` 只是把 `webui/` 同步进 `module/webroot/` 并打 zip：

```bash
./pack.sh    # → dist/OmniFont-v2.0.0.zip
```

## 已知限制

- 可变字体（VF）替换后字重过渡取决于字体本身的多轴定义
- 部分系统应用自带字体缓存，重启后完全生效
- 一次只能应用一个字体（不区分中英文字重组合）

## 许可

MIT © [yunyu614](https://github.com/yunyu614)
