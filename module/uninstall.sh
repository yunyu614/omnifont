#!/system/bin/sh
# OmniFont - 卸载清理（卸载全部槽位 + 恢复备份）

MODDIR=${0%/*}
TARGET=/data/system/theme/fonts/Roboto-Regular.ttf

# 卸载 overlay 链尾
mount 2>/dev/null | grep -q " $TARGET " && umount "$TARGET" 2>/dev/null

# 卸载所有直读槽位
for slot in MiSansVF_Overlay.ttf Roboto-Regular.ttf NotoSansCJK-Regular.ttc NotoSerifCJK-Regular.ttc DroidSansMono.ttf; do
    p="/system/fonts/$slot"
    [ -e "$p" ] || continue
    [ -L "$p" ] && continue        # 软链槽位指向 overlay 链尾，已在前面处理
    mount 2>/dev/null | grep -q " $p " && umount "$p" 2>/dev/null
done

# 恢复备份
[ -f "$MODDIR/backup/Roboto-Regular.ttf" ] && cp -f "$MODDIR/backup/Roboto-Regular.ttf" "$TARGET" 2>/dev/null

# 清理运行时
rm -f "$MODDIR"/config/current "$MODDIR"/config/current.new "$MODDIR"/config/current.disabled \
      "$MODDIR"/config/applied "$MODDIR"/config/slot_count "$MODDIR"/config/booting 2>/dev/null
rm -rf "$MODDIR/fonts" "$MODDIR/backup" 2>/dev/null

exit 0
