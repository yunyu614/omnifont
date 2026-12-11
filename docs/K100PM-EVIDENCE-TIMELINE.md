# K100PM 字体证据时间线

本文把两份不同时间采集的设备报告并列保存。两份报告不是同一时刻的系统状态，不能混成一张映射表。

## Snapshot A — OmniFont-profile-bundle.json

采集时间：2026-12-10 18:11 UTC。设备为 Redmi songyuan / OS4.0.9.0.XGNCNXM / Android 17 / SDK 37。Root 管理器识别为 KernelSU，Hybrid Mount 6.2.6 元数据可见，但 provider_active 和 system_overlay 均为 unknown；ROM 分类本身也报告 MIUI / HyperOS 属性冲突。

该快照包含 /system/etc/fonts.xml 和 /system/etc/font_fallback.xml：

- 命名 family sans-serif 声明 11 个 MiSansVF_Overlay.ttf 字重档位，postScriptName 为 MiSansVF，并带 wght axis。
- zh-Hans family 声明 MiSansVF.ttf 的 11 个字重档位和 wght axis。
- zh-Hant,zh-Bopo family 声明 MiSansTCVF.ttf 的 11 个字重档位和 wght axis。
- 通用 zh family 声明 MiSansL3.otf。

但同一快照中的 FontManagerService runtime dump 并未采用这些 XML 声明：

- Named Family (sans-serif) 仍指向 Roboto-Regular.ttf。
- Fallback Family [1] lang=zh 指向 MiSansL3.otf。
- Fallback Family [105] lang=zh-Hans 指向 NotoSansCJK-Regular.ttc face 2。
- Fallback Family [106] lang=zh-Hant,zh-Bopo 指向 NotoSansCJK-Regular.ttc face 3。
- Fallback Family [109] lang=ko 指向 NotoSansCJK-Regular.ttc face 1。

该快照的文件清单还显示 MiSansVF.ttf 是 /system/fonts 下指向 /product/fonts/MiSansVF.ttf 的符号链接；MiSansVF_Overlay.ttf 则指向 /data/system/theme/fonts/Roboto-Regular.ttf。也就是说，XML 文件名、磁盘路径和实际运行时 family 必须分别核验，不能看到 XML 中出现 MiSansVF 就断言系统正在用它。

该快照的 mountinfo 在采集进程视角下记录到 /system/fonts 的 KSU overlay，其 lowerdir 包含 Hybrid Mount 下的 omnifont/system/fonts 路径。但原始报告明确说明 mount namespace / mountinfo 只描述采集进程，不是 system_server 的命名空间证明；provider_active 仍为 unknown。

## Snapshot B — omnifont-plan-813.json

采集时间：2026-12-11 05:46 UTC。完整 JSON 有效，包含 801 条 XML font 记录，来源为：

- /system/etc/fonts.xml：297 条。
- /system/etc/font_fallback.xml：207 条。
- /system_ext/etc/hyper_fonts.xml：297 条。

这份较新的计划报告中，XML 清单没有 MiSansVF.ttf 或 MiSansVF_Overlay.ttf。MiSansL3.otf 仍是通用 zh fallback；zh-Hans 的 XML 声明与 FontManagerService runtime candidate 都指向 NotoSansCJK-Regular.ttc face 2。繁体中文使用 face 3，韩文使用 face 1；日文 XML 声明 face 0，但 runtime 摘要未明确给出 index。

## 工程结论

1. 两份报告显示系统字体配置在不同采集时点发生了变化；不能把 Snapshot A 的 MiSansVF XML 声明当成 Snapshot B 的当前映射。
2. Snapshot A 已经证明静态 XML 与 FontManagerService runtime dump 可以明显不一致。后续映射以运行时 family 为主，XML 作为配置来源证据，不可互相替代。
3. Snapshot A 的 KSU overlay 只证明采集进程视角存在 /system/fonts overlay，不能证明 system_server 看到了同一挂载。
4. 需要新的 system_server mount visibility 报告，逐个比对 MiSansVF、MiSansVF_Overlay、MiSansTCVF、MiSansL3、Roboto 和 CJK TTC 文件的进程视角哈希与模块 payload。
5. 在 system_server 可见性、字体二进制结构、TTC 共享引用、重启后的 Typeface 选择和真实字形渲染全部验证前，K100PM apply 必须保持 TARGET_MAP_INCOMPLETE。

## 参考采集文件

- OmniFont-profile-bundle.json（2026-12-10）：历史 XML、FontManager runtime、字体库存和采集进程 mountinfo。
- omnifont-plan-813.json（2026-12-11）：较新的 XML inventory 与 runtime candidate plan。