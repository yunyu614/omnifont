#!/usr/bin/env bash
# OmniFont 模块打包（KernelSU / Magisk 模块 ZIP）
set -euo pipefail
cd "$(dirname "$0")"

VER=$(sed -n 's/^version=//p' module/module.prop | head -1)
[ -n "$VER" ] || { echo "无法读取 module.prop 版本"; exit 1; }
OUT="dist/OmniFont-${VER}.zip"

rm -f "$OUT"
mkdir -p dist

[ -d module/webroot ] || { echo "module/webroot 不存在"; exit 1; }

# 确保运行时目录存在（缺失可能让 magic mount 静默失效）
mkdir -p module/fonts module/config module/backup module/system/fonts \
         module/engine module/adapters/managers module/adapters/roms \
         module/core module/font module/mount/backend module/mount/core module/safety
for d in fonts config backup system/fonts; do
    [ -e "module/$d/.gitkeep" ] || touch "module/$d/.gitkeep"
done

chmod 0644 module/module.prop
chmod 0755 module/*.sh module/bin/*.sh module/engine/*.sh \
          module/adapters/managers/*.sh module/adapters/roms/*.sh \
          module/core/*.sh module/font/*.sh module/mount/backend/*.sh \
          module/mount/core/*.sh module/safety/*.sh 2>/dev/null || true
chmod -R 0755 module/webroot
touch module/system/fonts/.gitkeep

# 使用系统临时目录备份，避免把备份文件本身打进 ZIP。
INDEX="module/webroot/index.html"
INDEX_BACKUP=$(mktemp "${TMPDIR:-/tmp}/omnifont-index.XXXXXX")
cp -f "$INDEX" "$INDEX_BACKUP"
restore_index() {
    if [ -f "$INDEX_BACKUP" ]; then
        cp -f "$INDEX_BACKUP" "$INDEX" 2>/dev/null || true
        rm -f "$INDEX_BACKUP"
    fi
    rm -f "${INDEX}.tmp.$$" 2>/dev/null || true
}
trap restore_index EXIT INT TERM

BUILD_TAG=$(date +%s)
sed "s/__BUILD__/$BUILD_TAG/g" "$INDEX_BACKUP" > "${INDEX}.tmp.$$"
mv -f "${INDEX}.tmp.$$" "$INDEX"
echo "build tag: $BUILD_TAG"

( cd module && zip -r -q "../$OUT" . \
    -x "*.log" -x "*.log.old" -x "__MACOSX/*" -x "*.tmp.*" -x "tmp/*" -x "config/lang-cache.tsv" -x "config/scan-cache.*" -x "config/class-cache.*" )

unzip -t "$OUT" >/dev/null
unzip -l "$OUT" | tail -3
ls -lh "$OUT"
echo "打包完成：$OUT"