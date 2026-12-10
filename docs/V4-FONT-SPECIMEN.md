# OmniFont 字体样本测试页

## 入口

安装包内 WebUI 的独立页面：

`font-specimen.html`

页面不依赖外部字体 CDN。可在 WebUI 内打开，也可在设备浏览器中打开。选择 CSS 字体族并勾选 300/400/500/700/900 字重，查看中文、英文、数字和符号样本。页面提供 JSON 导出，建议在字体变更前后各保存一份。

## 证据范围

导出 schema：`omnifont.font-specimen-evidence.v1`。

记录包括采集时间、UA、语言、视口、DPR、选择的 CSS family/weight、`document.fonts.check()` 结果及固定样本文本。报告会明确标记：
- 测试表面是 browser/WebView CSS；
- 字形外观需要人工视觉检查；
- 原生 Android Typeface selection 为 `not-established`；
- 第三方应用字体使用情况为 `not-observed`。

`document.fonts.check()` 不是字形来源证明，也不能确认每个字符都由目标字体绘制。WebView 使用 Chromium/CSS 字体选择路径，与原生 Android `Typeface`、应用自带 `res/font` 资源、assets 动态加载字体均不等价。页面无法读取其他应用进程、字体文件路径或 Typeface 对象。

## 对照流程

1. 在任何字体改动之前打开页面，导出 baseline JSON。
2. 完成独立的系统字体变更并重启后，再打开同一页面导出 after JSON。
3. 在相同设备、相同页面、相同 WebView 版本与相同选项下比较两份记录。
4. 先检查样本外观，再将结果与 OmniFont 的 profile-bundle / FontManagerService 证据并列分析。

如果 WebView 版本、系统版本、字体族或字重选项变化，应视为不同测试条件，不要直接归因于字体模块。

## 下一层：原生应用 Typeface 测试

原生测试必须由一个专门的 Android sample app 主动构造并展示已知 Typeface，例如 framework generic family、`Resources.getFont()` 资源字体以及从 app assets 加载的字体。它可以报告调用路径、请求参数、资源 ID/应用内资源标识和显示结果；Android 公共 API 通常不向普通应用提供足以证明底层实际字体文件路径的通用接口。

该 sample app 只能证明它自身的测试调用，不可代表任意第三方应用。对其他应用的 Typeface 请求、动态加载和 glyph shaping 仍需独立的进程级 instrumentation；OmniFont 当前不宣称具备这种观测能力。

## 自动对照

离线比较器 `module/webroot/v4/font-specimen-compare.js` 接受两份本 schema 报告，输出 `omnifont.font-specimen-comparison.v1`。它会检查测试表面、UA、语言、DPR、CSS family 和字重集合是否一致，并列出 `document.fonts.check()` 状态变化。条件不一致时标记为不可直接比较。即使条件一致，比较结果也只描述 WebView/CSS 观察，不会推断系统字体替换成功或原生应用已切换字体。
