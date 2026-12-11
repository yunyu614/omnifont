# K100PM 原生字形探针

在 `songyuan` 的 Android 17 上通过 `ascend` 启动独立 `app_process`。直接调用 `Typeface.create` 时，设备日志显示 `IllegalStateException: The Typeface is not fully initialized`。显式初始化探针进程的预装字体映射后，`TextRunShaper` 返回 36 条样本，字形 ID 均非零。

| Locale | 字重 | 中、骨、體、全角逗号、句号 | 拉丁 A |
| --- | --- | --- | --- |
| zh-Hans-CN | 400、700 | NotoSansCJK-Regular.ttc face 2 | Roboto-Regular.ttf face 0 |
| zh-Hant-TW | 400、700 | NotoSansCJK-Regular.ttc face 3 | Roboto-Regular.ttf face 0 |
| ja-JP | 400、700 | NotoSansCJK-Regular.ttc face 0 | Roboto-Regular.ttf face 0 |

证据范围为探针进程自行加载的预装字体映射。应用进程继承的字体映射、主题覆盖及 WebView 仍需各自取证。对 TTC 的文件级覆盖会触及上述多个 locale 共用的文件，因此此结果不能授权整文件替换。400 和 700 选到同一 TTC 文件及 face，不能据此判断最终字重是否合成。

## 运行中的应用进程：映射与挂载证据

同轮只读采集，`system_server`、SystemUI 与系统设置的 PID、启动时刻和各自挂载命名空间在各自采样前后保持一致。SystemUI 和系统设置的 `/proc/<pid>/maps` 均列出 `/product/fonts/MiSansVF.ttf`、`/product/fonts/MiSansL3.otf` 和 `/system/fonts/NotoSansCJK-Regular.ttc`。这些映射说明应用进程映射了文件，不能证明具体字符由哪个 face 绘制。

| 进程 | `/product` 的 MiSansVF / MiSansL3 | `/system` 的 Noto TTC |
| --- | --- | --- |
| `system_server` | EROFS `/product` | `/system/fonts` 的 KSU overlay |
| SystemUI | EROFS `/product` | `/` 的 EROFS 层 |
| 系统设置 | EROFS `/product` | `/` 的 EROFS 层 |

三个候选路径的 SHA-256 在三个进程中均一致。挂载层并不一致：即便系统服务能看到 KSU overlay，也不能据此认定普通应用能够读到其中的文件。该机 Hybrid Mount 6.2.6 配置显示 `default_mode = "overlay"`，未观察到 OmniFont 专属黑名单条目；这不是命名空间差异的根因证明。未来验收必须独立检查相关应用的实际打开文件与字形结果，不把 `system_server` 的成功作为全局成功。

## 普通应用进程探针：K100PM 真机结果

`Redmi/songyuan/songyuan:17/CP2A.260605.016/OS4.0.9.0.XGNCNXM:user/release-keys`：用户安装运行桌面版探针；从诊断应用的报告复核 36 项，零缺失、零未解析。简体、繁体、日语在 400/700 的汉字、标点和拉丁 A 均选用 `/data/system/theme/fonts/Roboto-Regular.ttf`，face 0，未报告变化轴。实际路径上的文件 SHA-256 为 `9768989c95efd09fc4b0ea741548aaf3b2a2acca0e180f711ce2a36ff4396ef0`，与当前 OmniFont 备份一致；离线 cmap 查出的 6 个 glyph ID 与探针逐项一致。这是当前主题的基线，不称作出厂字体。

`/data/system/fonts/theme_webview/Roboto-Regular.ttf` 当前已经指向同一文件。该链接不证明 WebView 实际选中了它。对这台设备的下一次受控试验，应针对单个现有主题文件，保留现有 WebView 链接、原始字节及 owner/mode/SELinux 标签，不覆盖共享 Noto TTC；启用和回退后都应再跑普通应用探针。两款用户候选字体的 face 0 均通过 34 个唯一汉字/标点/拉丁样本的静态 cmap 检查，但这不等于通过全覆盖、粗体、应用或回滚验收。此前未通过真机验收的通用主题后端不能直接作为这一试验的安全写入入口。

## 单文件替换与回滚：K100PM 真机结果

三极古拙楷书通过 34 个字符的静态覆盖筛查，但受控替换后重启，用户报告界面出现大量乱码；该候选的直接替换判定失败，不作为可用方案。未采到失败状态的逐字形报告，乱码根因未确认。恢复测试前的主题文件并再次重启后，真机哈希、权限、所有者和 SELinux 标签均与基线一致，WebView 链接未变；重启后新采的普通应用探针 36/36 项与测试前的字形 ID、文件路径和 face 一致。不得将回滚通过解释为替换兼容；不开放该直接替换路径。

诊断 APK 无权限声明，不改动主题、字体、挂载或系统设置。Instrumentation 在独立的普通应用进程中运行，不调用 `loadPreinstalledSystemFontMap()`，因此和 `app_process` 自建映射的结果分开记录。它仍不能证明其他应用或 WebView 的字形选择。

构建需要 Android 平台 JAR、R8/D8、`javac`、`aapt`、`keytool` 和 `apksigner`：

```sh
bash tools/font-probe-app/build.sh /path/to/sdk-jar-directory /path/to/new-output
```

待明确授权安装后，从可用的 Android shell 执行 instrumentation，并保存原始结果：

```sh
am instrument -w -r org.omnifont.diagnostics/.FontInstrumentation
```

宿主端检查运行状态、36 个语言/字重/字符组合、字形 ID 与文件来源：

```sh
node tools/font-probe-app/check-results.cjs instrumentation.txt
```

空路径或字形 ID 为零会标为未解析。`INSTRUMENTATION_CODE` 非成功、无完整结果、或样本不足时，不得用作验收。

## 可用路径：认证后的单文件主题替换

三极古拙楷书失败的原因已在离线复现：URO 20 992 个常用字只映射 10 357 个（约 49%），缺字 10 635 个；全字库正楷体映射 20 920 个、扩展 A 6 582/6 592、标点 64/64、ASCII 95/95，均不低于原字体。因此改用后者做真机验收。

真机流程与结果（`songyuan` / OS4.0.9.0.XGNCNXM / SDK 37）：

1. `omni.sh xiaomi-theme capture --from-backup` 记录原字体哈希、权限、属主、SELinux 标签与 WebView 链接目标。
2. `certify <SHA-256>` 只把离线认证过的候选写入允许列表。
3. `adopt <字体>` 接管现存替换；`verify` 返回 `applied`、元数据匹配。
4. `rollback` 与 `apply` 均经模块后端执行：写入后哈希 `de8ae6f3…`，权限 `755`、属主 `6101:6101`、标签 `u:object_r:theme_data_file:s0:c512,c768` 与原字体一致。
5. 重启后界面正常，SystemUI 映射该主题字体文件；模块 `xiaomi-theme status` 报告 `applied`。

后端 `mount/backend/theme_exact.sh` 的约束：候选哈希必须在允许列表；目标必须仍等于基线；同目录临时文件 + 元数据 + `mv -T` 原子替换 + 目录 sync；回退只恢复哈希等于 `applied.sha256` 的文件，第三方改动一律拒绝。旧 `theme_copy` 与旧启动路径在 K100PM 上仍被禁用。ZIP 结构校验 75/75。

尚未验证：普通应用探针在本次替换后的逐字形报告（需重跑诊断应用）、WebView 实际字形、多次重启稳定性、其他小米/Redmi 机型。
