# OmniFont Xiaomi Edition — 当前测试报告

## 构建基线

- 分支：fix/runtime-performance-coverage
- 提交：90ba95e672f5bfe7ed3db66660b7b7215b2e384a
- CI：[#853 — OmniFont CI](https://github.com/yunyu614/omnifont/actions/runs/48725246433)
- 结果：**全部通过**
- 构建产物：OmniFont-review-882（Artifact ID：16491368476）
- Artifact SHA-256：3b66603337e011713f846557d742eeb6b48289d63dcb044bbd23a49c334f0af5
- 内层模块 ZIP：OmniFont-v4.1.0-rc.2.zip（181,256 bytes），SHA-256：93b7d0f2e5341a6425137c4a733e6fe09d679d2162ecb4e59e2275846153f69a；已执行 unzip -t 校验
- Artifact 大小：169,442 bytes；有效期至 2026-12-25

## 自动化验证

| 检查项 | 结果 |
|---|---|
| 全部模块 Shell 脚本语法、pack.sh | 通过 |
| Xiaomi / MIUI / HyperOS 与 Root manager 识别 | 通过 |
| 小米 Profile、运行时 family 与 XML 清单 fixture | 通过 |
| XML 扫描失败时丢弃部分输出并保持 JSON 完整 | 通过 |
| system_server mount namespace / 文件可见性模拟 | 通过 |
| SFNT / TTC 双 face、表目录边界与损坏偏移模拟 | 通过 |
| TTC 导入和应用预检路径 | 通过 |
| 事务锁、扫描缓存、更新恢复、多分区挂载模拟 | 通过 |
| 字体预检、主题备份恢复、backend selection | 通过 |
| WebUI JavaScript、字体解析器和 specimen 测试 | 通过 |
| 模块 ZIP 构建与结构校验 | 通过 |

## 本次修复范围

- 纠正 K100PM 映射文档：候选 813 的完整报告未发现 MiSansVF.ttf；MiSansL3.otf 属于通用 zh fallback；zh-Hans XML 与运行时候选指向 NotoSansCJK-Regular.ttc face 2。
- 新增只读 system_server 挂载可见性探针，比较 system_server 进程视角文件与模块 payload 的 SHA-256，覆盖 MiSansVF、MiSansVF_Overlay、MiSansTCVF、MiSansL3、Roboto 和 Noto CJK TTC。
- 修复 TTC 被当成普通 SFNT 文件解析的问题；逐面检查 face header、表目录和表数据边界。
- cmap 检查遍历 encoding records 并校验 format 4/12 子表长度和边界。
- TTC 导入和应用预检先执行完整容器验证，再输出逐面报告。
- WebUI 增加 system_server 挂载可见性检查入口；修正旧的 MiSansVF 映射文案。

## 不能由 CI 证明的事项

以下事项仍未在 Redmi K100PM / HyperOS / KernelSU 3.3.1 + Hybrid Mount 6.2.6 真机完成验证：

1. OmniFont 覆盖是否进入 system_server 实际使用的 mount namespace。
2. 重启后 FontManagerService 是否解析到目标字体文件。
3. 中文标点、常用汉字、粗体/细体、斜体以及繁体/日文/韩文 fallback 的真实渲染。
4. SystemUI 稳定性、第三方应用 Typeface 选择和长时间运行表现。
5. 实机禁用、回滚、卸载和异常启动恢复。

因此 K100PM 字体写入仍返回 TARGET_MAP_INCOMPLETE，不会创建挂载事务或写入系统字体。OmniFont-review-853 是可安装的只读诊断候选，不是已验证可应用字体的正式包。候选 739 已被反馈显示异常，不应继续作为可用方案。

## 发布门槛

必须先取得目标设备的 system_server 挂载证据，再进行一次严格受控的字体应用/重启/渲染/恢复验证。CI 通过、模块 ZIP 可安装、Root 管理器识别成功，都不能替代这项真机验收。