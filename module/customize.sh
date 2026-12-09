#!/system/bin/sh
# OmniFont - 安装初始化（KernelSU customize 钩子）

MODDIR=$(cd "$(dirname "$0")" && pwd)

mkdir -p "$MODDIR/config" "$MODDIR/fonts" "$MODDIR/backup" 2>/dev/null
chmod 0755 "$MODDIR"/bin/*.sh 2>/dev/null
chmod 0755 "$MODDIR"/*.sh 2>/dev/null
chmod 0777 "$MODDIR/fonts" 2>/dev/null

# 记录安装时间
date '+%Y-%m-%d %H:%M:%S' > "$MODDIR/config/installed_at" 2>/dev/null

exit 0
