#!/system/bin/sh
# OmniFont - 安装初始化
#
# 极简：只用 $0 截路径，不 cd、不 source、不依赖外部文件。
# 任何失败都吞掉，最后无条件 exit 0。

MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=$(pwd)

mkdir -p "$MODDIR/config" "$MODDIR/fonts" "$MODDIR/backup" "$MODDIR/system/fonts" 2>/dev/null

chmod -R 0755 "$MODDIR/bin" "$MODDIR/engine" "$MODDIR/adapters" 2>/dev/null
chmod 0755 "$MODDIR"/*.sh 2>/dev/null
chmod 0644 "$MODDIR/module.prop" 2>/dev/null
chmod 0777 "$MODDIR/fonts" "$MODDIR/config" 2>/dev/null

# 升级时从旧位置搬字体
[ -d /data/adb/modules/omnifont/fonts ] && cp -an /data/adb/modules/omnifont/fonts/. "$MODDIR/fonts/" 2>/dev/null
[ -d /data/adb/omnifont/vault/fonts ] && cp -an /data/adb/omnifont/vault/fonts/. "$MODDIR/fonts/" 2>/dev/null

date '+%Y-%m-%d %H:%M:%S' > "$MODDIR/config/installed_at" 2>/dev/null
exit 0
