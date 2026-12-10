# OmniFont v4 ROM 字体配置解析器

## 当前职责

`module/webroot/v4/rom-font-profile.js` 是只读 Android `familyset` XML 元数据解析器。输入为调用方读取到的 XML 字符串，输出 family、font、alias 的结构化摘要。解析器不读取设备文件、不写入系统路径、不执行挂载。

## 当前提取字段

- family：`name`、`lang`、`variant`、`fallbackFor`
- font：文本文件名、`weight`、`style`、`postScriptName`、`supportedAxes`
- alias：`name`、`to`、`weight`
- 诊断：family/font/alias 数量、无效或缺失字段、未声明 alias 目标提示

## 安全边界

- 输入最大 4 MiB，节点数最多 50,000，嵌套深度最多 64。
- 禁止 DOCTYPE、外部实体和自定义实体；未知实体、重复属性、错配闭合标签均拒绝。
- 不支持的 XML 声明直接拒绝，不尝试宽松修复。
- 解析结果只代表 XML 中读到的声明，不代表字体文件存在、字体内容有效或 ROM 实际采用该配置。

## 尚未实现

- OEM 自定义 XML 扩展及 Android 配置继承语义。
- `font` 文件实际路径解析、文件哈希与字体文件交叉校验。
- 多配置文件合并优先级、overlay 资源来源、运行时 Typeface 实际选择验证。
- ROM Profile 兼容等级与变更计划生成。

因此，当前解析器不能作为 apply 的授权依据。未知结构必须保持只读并 fail-closed。