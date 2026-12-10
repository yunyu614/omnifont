# OmniFont 构建与验收说明

## 构建环境

- Linux / Ubuntu
- Bash（构建脚本与 CI）
- POSIX sh（模块运行脚本）
- zip、unzip
- Node.js 22（WebUI 与字体解析测试）

## 本地构建

在仓库根目录运行：

```bash
bash pack.sh
```

输出路径由 module/module.prop 的 version 字段决定，例如：

```text
dist/OmniFont-v4.0.0-rc.1.zip
```

## 本地关键验收

```bash
find module -type f -name '*.sh' -exec sh -n {} \;
bash -n pack.sh
sh test/v4-manager-detect.sh
sh test/mount-transaction.sh
sh test/preflight.sh
sh test/verify-zip.sh "dist/OmniFont-$(sed -n 's/^version=//p' module/module.prop | head -1).zip"
```

完整测试矩阵以 .github/workflows/ci.yml 为准。

## CI Artifact 与正式 Release

- Actions Artifact 是短期构建产物；下载后先解压外层 Artifact，再取内部模块 ZIP。
- 只有 CI 全部通过且候选包经过设备验证后，才应发布正式 Release。
- README 不应固定引用旧 Artifact；应引导用户进入 Actions 页面选择最新成功运行。
- 发布包建议包含模块 ZIP、SHA-256 摘要和变更说明；如启用签名，还应提供签名文件和公钥指纹。

## 安全边界

自动化测试只能证明测试覆盖范围内的脚本逻辑、包结构和模拟行为。它不能证明特定 Root 管理器在特定 ROM 上一定完成挂载，也不能证明 SystemUI 实际使用了目标字体。设备验收应记录 ROM、Android、管理器版本、挂载后端、应用前后字体证据和恢复结果。
