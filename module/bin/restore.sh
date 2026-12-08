#!/system/bin/sh
# OmniFont - 还原系统默认字体

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
TARGET=/data/system/theme/fonts/Roboto-Regular.ttf

# 解除挂载
mount | grep -q " $TARGET " && umount "$TARGET" 2>/dev/null

# 恢复备份
if [ -f "$MODDIR/backup/Roboto-Regular.ttf" ]; then
    cp -f "$MODDIR/backup/Roboto-Regular.ttf" "$TARGET" 2>/dev/null
fi

rm -f "$MODDIR/config/current" "$MODDIR/config/applied" 2>/dev/null

echo '{"ok":true,"restored":true,"reboot":true}'
exit 0
