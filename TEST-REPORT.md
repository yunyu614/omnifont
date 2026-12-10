# 测试报告（v3.0.0-r6）

## 本轮 CI（GitHub Actions）

- 基准提交：`c4791c36c339b18ad95f751ee6aea904f1d0c9a8`
- 结果：**成功**
- [CI 运行记录](https://github.com/yunyu614/omnifont/actions/runs/48474171409)

| 检查 | 结果 |
|---|---|
| module 下全部 Shell 脚本 `sh -n` | 通过 |
| `pack.sh` Bash 语法 | 通过 |
| `v3.0.0-rN` 更新版本比较单元测试 | 通过 |
| 中断更新恢复器模拟测试 | 通过 |
| 多分区挂载事务（跨分区替换/中断回滚/外部链接保护） | 通过 |
| `module/webroot/app.js` Node 语法 | 通过 |
| 构建模块 ZIP | 通过 |
| `test/verify-zip.sh` 包结构校验 | 通过 |
| 构建后恢复 WebUI 源 index.html | 通过 |
| ZIP 不包含临时备份文件 | 通过 |
| 上传安装包构建产物 | 通过（artifact：`OmniFont-v3.0.0-r6`，约 102 KB，保留 14 天） |

**本次 CI 证明静态语法、更新版本比较、更新恢复器模拟、多分区挂载事务模拟、打包结构和构建清理流程通过，不等于真实字体挂载功能测试通过。** 本轮没有在 CI 中运行依赖 Android 字体目录的 `selftest.sh` / `txn.sh`，也没有真实 Root 环境或 SystemUI。

## r6 新增逻辑的验证边界

- HyperOS/MIUI：PostScript name 改写、TTC 第 0 面提取、主题链回滚均已加入 fail-closed 校验；尚未在真实 HyperOS/MIUI 上验证 SystemUI 是否实际绘制新字体。
- 多分区：状态和槽位数据已覆盖 8 个分区；Shell 语法与包结构通过，尚未在设备上验证每个管理器的实际挂载时序。
- 回滚：Boot Guard、手动恢复、卸载统一调用多分区 magic-mount rollback；尚未执行真实 bootloop / 卸载恢复测试。
- WebUI：首屏骨架、延迟槽位扫描、状态文案区分已更新；JavaScript 语法通过，白屏是否彻底消失仍需目标设备 WebView 验证。

---

## 汇总

| 测试 | 数量 | 通过 | 失败 |
|---|---|---|---|
| `test/selftest.sh` | 38 | 38 | 0 |
| `test/verify-zip.sh` | 31 | 31 | 0 |
| `test/txn.sh`（新增） | 8 | 8 | 0 |
| `sh -n` 全脚本 | 80 文件 | 全 | 0 |
| `node --check` webroot | 2 文件 | 2 | 0 |

## 事务中断测试明细（test/txn.sh，r4 历史记录）

> 以下是 r4 旧事务语义下的历史记录；r6 已改为恢复旧基线，新的跨分区中断测试见上方 CI。

```text
1. 建立基线（2 槽位）                          ✓
2. 暂存生成后 SIGKILL → 旧结构保留（2 个）       ✓
3. 被杀后暂存残留 1 个（预期行为）               ✓
4. 下次 apply 清掉残留                          ✓
5. 替换前 SIGKILL → 旧结构保留（2 个）           ✓
6. 写事务记录前 SIGKILL → 结构已切换             ✓
7. 中断后 verify 正确报错（结构不一致）          ✓
8. 中断后 rollback 清空（0 残留）                ✓
```

测试环境：容器（proot），非真机。

## 字体引擎实测

| 文件 | 结果 |
|---|---|
| `NotoSansCJK-Regular.ttc` | faces=5 全部 ok，cjk 99% kana 98% hangul 99% |
| `NotoSerif-Regular.ttf` | latin 94% greek 88% cyrillic 100% |
| `MiSansArabicVF.ttf` | fvar wght:150-700，size 159072 |

## 更新事务测试（函数级）

```text
_validate_stage  3 项：完整结构通过 / 缺 core 拒绝 / 语法错误拒绝
_backup         10 项：备份成功 / 清单 56 行 / 7 个目录齐全
_restore_from    2 项：恢复成功内容还原 / 备份不存在拒绝
```

## 签名测试

```text
正常文件验签 → Signature Verified Successfully (exit 0)
篡改文件验签 → Signature Verification Failure (exit 1)
```

## 槽位语言匹配实测

```text
只设中文字体    11 槽位 → 2 槽位（仅 NotoSansCJK / NotoSerifCJK）
中英都设        2 CJK→中文字体，9 西文→拉丁字体
lang 判定       拉丁字体=latin，CJK TTC=cjk
unicode 扫描    NotoSerif 0.05s，NotoSansCJK TTC 0.45s（原 86s）
缓存命中        0.025s
```

## 未测试

1. 真机任何平台
2. 真实下载（容器到 GitHub 不通）
3. 真实切换的成功路径
4. 更新中途下载失败 / 解压失败 / 去重
5. WebUI 白屏根因（缺真机日志）
