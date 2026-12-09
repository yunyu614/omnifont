#!/system/bin/sh
# OmniFont - 还原系统字体（卸载全部槽位）

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
TARGET=/data/system/theme/fonts/Roboto-Regular.ttf
LOG="$MODDIR/omnifont.log"

log() { echo "[$(date '+%H:%M:%S')] $*" >> "$LOG" 2>/dev/null; }

# 1. 卸载 overlay 链尾
mount 2>/dev/null | grep -q " $TARGET " && umount "$TARGET" 2>/dev/null

# 2. 卸载直读槽位
for slot in MiSansVF_Overlay.ttf Roboto-Regular.ttf NotoSansCJK-Regular.ttc NotoSerifCJK-Regular.ttc DroidSansMono.ttf; do
    p="/system/fonts/$slot"
    [ -e "$p" ] || continue
    [ -L "$p" ] && continue        # 软链槽位指向 overlay 链尾，已在前面处理
    mount 2>/dev/null | grep -q " $p " && umount "$p" 2>/dev/null
done

# 3. 恢复备份
if [ -f "$MODDIR/backup/Roboto-Regular.ttf" ]; then
    cp -f "$MODDIR/backup/Roboto-Regular.ttf" "$TARGET" 2>/dev/null && log "已恢复备份字体"
fi

# 4. 清状态
rm -f "$MODDIR/config/current" "$MODDIR/config/current.new" "$MODDIR/config/applied" \
      "$MODDIR/config/slot_count" "$MODDIR/config/booting" 2>/dev/null

log "已还原"
echo '{"ok":true,"restored":true,"reboot":true}'
exit 0
