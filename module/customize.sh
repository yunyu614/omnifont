#!/system/bin/sh
# OmniFont - 安装初始化
#
# 故意极简：只用 $0 截路径，不 cd、不 source、不依赖任何外部文件。
# 这是 v1.0.0 能装的原因，v2.0.0 加了 source 才挂的。
# 任何失败都吞掉，最后无条件 exit 0。

MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=$(pwd)

mkdir -p "$MODDIR/config" "$MODDIR/fonts" "$MODDIR/backup" 2>/dev/null
chmod -R 0755 "$MODDIR/bin" 2>/dev/null
chmod 0755 "$MODDIR"/*.sh 2>/dev/null
chmod 0777 "$MODDIR/fonts" 2>/dev/null
chmod 0644 "$MODDIR/module.prop" 2>/dev/null

# 从旧位置把字体搬过来（升级时）
[ -d /data/adb/modules/omnifont/fonts ] && cp -an /data/adb/modules/omnifont/fonts/. "$MODDIR/fonts/" 2>/dev/null
[ -d /data/adb/omnifont/vault/fonts ] && cp -an /data/adb/omnifont/vault/fonts/. "$MODDIR/fonts/" 2>/dev/null

date '+%Y-%m-%d %H:%M:%S' > "$MODDIR/config/installed_at" 2>/dev/null
exit 0
