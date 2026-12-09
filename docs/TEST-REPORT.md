# OmniFont v2.1.0 测试报告

构建时间：2026-12-09
构建产物：`dist/OmniFont-v2.1.0.zip`（52 文件，59 KB，md5 `4fbd897f4502a9dcd412574c4dbac06c`）

## 测试环境

- 构建/逻辑测试：Ubuntu 24.04 proot（可读 `/system`，无 `/data` 写权限，无 getprop）
- 无法完成：真机开机测试、SELinux context 验证、SystemUI 实际渲染

**所有"未验证"项已如实标注，无伪造记录。**

## 一键回归

```sh
sh test/selftest.sh      # 22 项：语法/JSON/缓存/分类/幂等/守卫/adapter
sh test/verify-zip.sh    # 29 项：结构/权限/垃圾文件/大小
```

22 项检查：语法、7 个 JSON 输出、缓存一致性、4 个分类用例、幂等性、3 个开机守卫用例、adapter 有效性。

## 已通过

| 测试 | 方法 | 结果 |
|---|---|---|
| Shell 语法 | `sh -n` 全部 40+ 脚本 | 通过 |
| 字体扫描 | 容器内扫真实 `/system/fonts` | 230 槽位，路径/分区/大小正确 |
| fonts.xml 解析 | 解析真实 HyperOS fonts.xml（81 KB） | 53 条 family→file 关系，含 `<axis/>` 嵌套 |
| 槽位分类 | classifier 对 230 槽位分类 | 5 个 protected，core 槽位识别正确 |
| 分类误判修复 | `CarroisGothicSC` / `sans-serif` | 已修正为 fallback / 非衬线 |
| 计划生成 | planner + 假字体配置 | 9 个 core 槽位计划正确 |
| 挂载引擎 | mount-engine module-mount | 生成 9 个软链，全部 `readlink -f` 有效 |
| 状态查询 | `bin/status.sh` | JSON 合法，mounted 判定正确 |
| 诊断 | `bin/omni.sh doctor` | 各段输出正常 |
| 管理器探测 | detector（容器） | 返回 Generic/AOSP，无崩溃 |
| Adapter 调度 | adapter.sh manager/rom/strategy | 正确分发 |
| ZIP 结构 | unzip 检查 | module.prop / 脚本在根，权限 755，无测试垃圾 |
| WebUI 语法 | `node --check` | 通过 |
| WebUI 字段对接 | status 输出 vs app.js 读取 | manager/rom/strategy/slots/slotTotal 一致 |
| 中英文分离 | planner + cjk/latin 配置 | 拉丁槽位用英文字体、CJK 槽位用中文字体 |
| core-main 角色 | MiSansVF_Overlay 分类 | 修正为 core-main，不再被英文字体顶替 |
| JSON 合法性 | 三个输出用 python json.load 校验 | status/planner 合法（fonts 数组曾拼错，已修） |
| 幂等性 | mount-engine 重复执行 | 10→10 槽位，不累积 |
| 性能 | 扫描缓存 + tsv 通道 | mount-engine 60s+ → 4.5s |
| 槽位明细 | `omni.sh slots-detail` | 230 槽位，含 role/risk/replace/state，JSON 合法 |
| WebUI 槽位页 | 分区/用途/状态三组筛选 | JS 语法通过，数据链路对齐 |
| 自测脚本 | `sh test/selftest.sh` | 19 项全通过 |
| Android 兼容 | 去除 `sed -i` | boot-guard 改用 awk + 原子替换 |

## 未验证（真机必测）

| 项目 | 等级 | 说明 |
|---|---|---|
| HyperOS theme-copy 实机生效 | B | 复制到 `/data/system/theme/fonts` 后 SystemUI 是否立即/重启后读取 |
| 开机保护实际拦截 bootloop | B | boot-guard 回滚路径未在真实 bootloop 中触发 |
| SELinux context 继承 | B | cp 到 theme_data_file 目录后文件 context 是否符合预期 |
| Magisk / APatch / KernelSU-Next / SukiSU | C | adapter 逻辑在，未在对应管理器实机验证 |
| Pixel / OneUI / ColorOS / OxygenOS / OriginOS / Flyme | C | 目录规则与探测逻辑在，未实机 |
| TTC/OTF 替换 | B | 工具链在，未逐格式实机替换验证 |
| 中英文分离（cjk/latin） | B | 配置与 planner 支持，实机多槽位行为未验证 |

## 已知限制

1. AOSP 的 module-mount 依赖管理器 magic mount 正确映射 `$MODDIR/system/fonts`；若管理器不支持，字体不生效（不会卡开机）。
2. HyperOS 的 theme-copy 只替换 `Roboto-Regular.ttf` 单入口（该 ROM 的字体链设计如此），多语言字体需要 Play 字体或 ROM 自身支持。
3. `planner.sh` 的 module-mount 分支输出计划时每次都会重新调用 classifier（230 槽位约 0.5s），可在后续版本加缓存。
4. 容器内 `/product`、`/vendor` 不可见，扫描到的 fallback 字体大小为 symlink 大小（真机为真实大小）。

## 升级迁移

从 v2.0.0 升级：`customize.sh` 会从旧模块目录和 vault 搬字体，配置保留（`config/current` 等文件不删）。

回退到 v1.x：删除 `config/boot-state`、`config/webview-orig`，执行 `bin/omni.sh restore`。
