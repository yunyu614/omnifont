# OmniFont 小米版

> 给小米 / Redmi 手机换系统字体的小工具：不刷机、不装 APK，装成 Root 模块就能把**全字库 TTF 字体文件**设成手机全局字体，改坏了随时还原。

## 它是干什么的

手机自带字体看腻了？把**全字库 TTF 字体文件**（例如 `全字库正楷体.ttf`）放进模块，执行一条命令，重启后全系统（桌面、设置、微信等应用界面）都换成新字体。
不修改系统分区，卸载模块、执行回滚就能回到原样。

## 现在能用吗

- **已实测**：Redmi K100 Pro Max（songyuan / M098FE），Android 17 / HyperOS（构建 CP2A.260605.016），KernelSU + Hybrid Mount。换成「全字库正楷体」后重启，界面全部正常，回滚也验证过。
- **其他小米 / Redmi**：走的是同一条系统主题字体路径，步骤完全一样；但没有在那些机型上实测，第一次用建议先备份、确认能进救援模式。

## 三步用起来

1. **装模块**：把 `dist/` 里的 zip 导入 Root 管理器安装，重启。
2. **放字体**：把全字库 TTF 文件拷到 `/data/adb/modules/omnifont/fonts/`。
3. **换字体**（手机终端，root 下执行）：

   ```sh
   sh /data/adb/modules/omnifont/bin/omni.sh xiaomi-theme certify <TTF文件的SHA-256>
   sh /data/adb/modules/omnifont/bin/omni.sh xiaomi-theme apply <TTF文件名>
   ```

   重启后生效。查状态用 `xiaomi-theme status`，验收用 `xiaomi-theme verify`。

   > 小米 / Redmi 机型上，WebUI 里点「应用」也会走同一条路径：模块会先自动检查字符覆盖，缺字的字体直接拒绝并说明原因，通过后才写入。

## 怎么还原（`xiaomi-theme rollback`）

想换回系统原字体时，执行：

```sh
sh /data/adb/modules/omnifont/bin/omni.sh xiaomi-theme rollback
```

然后重启，界面恢复原厂字体。

**为什么必须用这条命令**：换字体是把 TTF 文件**复制**到系统主题目录 `/data/system/theme/fonts/Roboto-Regular.ttf`（不是挂载），所以**直接卸载模块不会自动还原**，字体还是新的。卸载模块前请先 rollback。

**它做了什么**：

1. 先核对当前字体是不是模块写进去的字节（`applied.sha256` 里记录的值）；
2. 是的话，把备份 `/data/adb/modules/omnifont/backup/theme-orig/Roboto-Regular.ttf` 复制到同目录临时文件；
3. 还原原文件的权限、属主（`6101:6101`）和 SELinux 标签；
4. 原子替换回去、刷新目录，重启后生效。

**安全**：当前字体如果被别的工具改过、和记录不一致，它会拒绝覆盖并报错，不会把别人的修改冲掉。

**什么时候用**：换回原字体、想换别的字体（先 rollback 再 apply）、或者卸载模块之前。

**只读检查**：`xiaomi-theme status` 看当前是不是应用状态，`xiaomi-theme verify` 校验字节和元数据，两条都不改任何东西。

## 为什么要先 certify

不是随便什么字体都能当系统字体：必须是**全字库 TTF**，缺字的字体换上会满屏方块、乱码。
`certify` 只放行**离线核对过字符覆盖**的字体——汉字、标点、英文、假名和常用符号的覆盖率都不能低于原系统字体。
自己找的字体，先在同仓库的 `tools/check-xiaomi-font.cjs` 里跑一遍，通过后再 certify。

## 工具替你守的规则

- 只改**一个**主题字体文件，权限、属主、SELinux 标签保持和原文件一致；
- 动手前必须有**校验过的原字体备份**，备份不成立就拒绝写入；
- 同目录临时文件 + 原子替换，写到一半失败也不会留下半个文件；
- 回滚只还原**自己写进去的字节**，如果文件被别的东西改过，一律拒绝覆盖；
- 所有查询、校验命令都是只读的，不会动系统。

## 支持范围

| 项目 | 状态 |
|---|---|
| Redmi K100 Pro Max / HyperOS 17（SDK 37） | ✅ 已实测 |
| 其他小米 / Redmi（MIUI / HyperOS） | 同一路径，未逐机型实测 |
| Magisk / KernelSU / KernelSU Next / SukiSU / APatch | 代码已适配，目前只实测 KernelSU |
| AOSP / 三星 / OPPO / vivo / 魅族等非小米 ROM | ❌ 不支持 |

## 已知限制

- 换字体需要重启才生效；
- 目前验证的是全字库 TTF（字符覆盖完整）；TTC、OTF、缺字字体未验证，别直接上；
- 游戏自绘文字、应用内置字体不保证跟着变；
- 同一机型不同系统版本字体配置可能不同，跨版本升级后建议重新跑一次 `status`；
- 首次使用请先备份，确保能进恢复模式。

## 开发者

```sh
bash pack.sh            # 输出 dist/OmniFont-*.zip
sh test/verify-zip.sh   # ZIP 结构与必需文件校验
```

CI 会跑全部 shell / Node 测试和打包校验；CI 通过只代表自动检查通过，不等于真机字体生效。
真机证据与限制记录在 `docs/` 下，单元测试用例在 `test/` 下。
