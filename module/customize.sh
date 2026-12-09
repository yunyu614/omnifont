#!/system/bin/sh
# OmniFont - 安装初始化

MODDIR=$(cd "$(dirname "$0")" && pwd)

mkdir -p "$MODDIR/config" "$MODDIR/fonts" "$MODDIR/backup" "$MODDIR/system/fonts" 2>/dev/null
chmod 0755 "$MODDIR"/*.sh "$MODDIR"/bin/*.sh 2>/dev/null
chmod -R 0755 "$MODDIR/webroot" 2>/dev/null
chmod 0777 "$MODDIR/fonts" "$MODDIR/config" 2>/dev/null

date '+%Y-%m-%d %H:%M:%S' > "$MODDIR/config/installed_at" 2>/dev/null

# 记录安装环境，便于排障
sh "$MODDIR/bin/env.sh" json > "$MODDIR/config/install-env.json" 2>/dev/null

exit 0
