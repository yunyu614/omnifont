#!/usr/bin/env bash
# OmniFont 模块打包（KernelSU 模块 zip）
set -euo pipefail
cd "$(dirname "$0")"

VER=$(sed -n 's/^version=//p' module/module.prop | head -1)
OUT="dist/OmniFont-${VER}.zip"

rm -f "$OUT"
mkdir -p dist

# 同步 WebUI 到模块
# module/webroot 是唯一源，webui/ 是历史副本，不再覆盖
[ -d module/webroot ] || { echo "module/webroot 不存在"; exit 1; }

# 确保运行时目录存在（缺一个就可能让 magic mount 静默失效）
mkdir -p module/fonts module/config module/backup module/system/fonts \
         module/engine module/adapters/managers module/adapters/roms \
         module/core module/font module/mount/backend module/mount/core module/safety
# 空目录需要占位文件，否则 zip/git 都可能丢
for d in fonts config backup system/fonts; do
    [ -e "module/$d/.gitkeep" ] || touch "module/$d/.gitkeep" 2>/dev/null
done

# 权限：module.prop 必须 644，否则部分管理器读不到
chmod 0644 module/module.prop
chmod 0755 module/*.sh module/bin/*.sh module/engine/*.sh \
          module/adapters/managers/*.sh module/adapters/roms/*.sh \
          module/core/*.sh module/font/*.sh module/mount/backend/*.sh \
          module/mount/core/*.sh module/safety/*.sh 2>/dev/null || true
chmod -R 0755 module/webroot
mkdir -p module/system/fonts && touch module/system/fonts/.gitkeep

# WebView 会缓存 app.js，用时间戳强制重新拉取。
# 先备份再用占位替换，打包后恢复，否则占位符被永久吃掉，下次打包失效。
BUILD_TAG=$(date +%s)
cp -f module/webroot/index.html module/webroot/.index.html.bak 2>/dev/null
sed -i "s/__BUILD__/$BUILD_TAG/g" module/webroot/index.html 2>/dev/null || true
echo "build tag: $BUILD_TAG"

# 打包（排除占位与临时）
( cd module && zip -r -q "../$OUT" . \
    -x "*.log" -x "*.log.old" -x "__MACOSX/*" )

# 恢复 index.html 里的占位符，保持仓库里是可重复打包的状态
if [ -f module/webroot/.index.html.bak ]; then
    mv -f module/webroot/.index.html.bak module/webroot/index.html 2>/dev/null
fi

# 校验
unzip -l "$OUT" | tail -3
ls -lh "$OUT"
echo "打包完成：$OUT"
