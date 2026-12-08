#!/system/bin/sh
# OmniFont - 卸载清理

MODDIR=$(cd "$(dirname "$0")" && pwd)
TARGET=/data/system/theme/fonts/Roboto-Regular.ttf

# 解除挂载
mount 2>/dev/null | grep -q " $TARGET " && umount "$TARGET" 2>/dev/null

# 恢复备份
[ -f "$MODDIR/backup/Roboto-Regular.ttf" ] && cp -f "$MODDIR/backup/Roboto-Regular.ttf" "$TARGET" 2>/dev/null

# 清理运行时残留
rm -f "$MODDIR/config/current" "$MODDIR/config/current.new" "$MODDIR/config/applied" 2>/dev/null
rm -rf "$MODDIR/fonts" 2>/dev/null
rm -rf "$MODDIR/backup" 2>/dev/null

exit 0
