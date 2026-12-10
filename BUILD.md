# 构建说明

## 环境

- Linux（容器或主机均可）
- `sh`（POSIX）、`unzip`、`openssl`（仅签名用）

## 构建

```sh
bash pack.sh
```

输出 `dist/OmniFont-v3.0.0-r4.zip`。

## 签名（可选）

```sh
openssl pkeyutl -sign -inkey keys/private.pem -rawin \
  -in dist/OmniFont-v3.0.0-r4.zip -out dist/OmniFont-v3.0.0-r4.zip.sig
```

公钥已内置在 `module/config/update-pubkey.pem`。

## 测试

```sh
sh test/selftest.sh      # 35 项功能自检
sh test/verify-zip.sh    # 31 项包结构校验（自动取 dist/ 最新）
sh test/txn.sh           # 8 项事务中断恢复
```

## 关键约定

- `module/webroot/` 是 WebUI 唯一源。根目录 `webui/` 是历史副本，**pack.sh 不再覆盖**（曾经因此丢失 diagnostics.html 和防白屏改造）。
- `module/system/fonts/` 只放占位 `.gitkeep`，真实软链由 apply 生成，不进仓库。
- `keys/private.pem` 在 `.gitignore`，**不得提交**。
