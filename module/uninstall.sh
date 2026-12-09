#!/system/bin/sh
# OmniFont - 卸载清理

MODDIR=${0%/*}

# 卸载所有已挂槽位
for f in "$MODDIR"/system/fonts/*; do
    [ -e "$f" ] || continue
    p="/system/fonts/$(basename "$f")"
    mount 2>/dev/null | grep -q " $p " && umount "$p" 2>/dev/null
done

THEME=/data/system/theme/fonts/Roboto-Regular.ttf
mount 2>/dev/null | grep -q " $THEME " && umount "$THEME" 2>/dev/null
[ -f "$MODDIR/backup/Roboto-Regular.ttf" ] && cp -f "$MODDIR/backup/Roboto-Regular.ttf" "$THEME" 2>/dev/null

rm -rf "$MODDIR/system" "$MODDIR/fonts" "$MODDIR/backup" "$MODDIR/tools-out" 2>/dev/null
rm -f "$MODDIR"/config/current "$MODDIR"/config/current.new "$MODDIR"/config/current.disabled \
      "$MODDIR"/config/applied "$MODDIR"/config/slot_count "$MODDIR"/config/bind_count \
      "$MODDIR"/config/booting 2>/dev/null

exit 0
