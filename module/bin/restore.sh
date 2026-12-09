#!/system/bin/sh
# OmniFont - 还原系统字体（卸载全部槽位）

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
LOG="$MODDIR/omnifont.log"

log() { echo "[$(date '+%H:%M:%S')] $*" >> "$LOG" 2>/dev/null; }

# 1. 用生成目录里的槽位名精确 umount
if [ -d "$MODDIR/system/fonts" ]; then
    for f in "$MODDIR/system/fonts"/*; do
        [ -e "$f" ] || continue
        n=$(basename "$f")
        p="/system/fonts/$n"
        [ -e "$p" ] || continue
        mount 2>/dev/null | grep -q " $p " && umount "$p" 2>/dev/null
    done
fi

# 2. 再扫一遍已知槽位（生成目录可能已被清）
for n in $(sh "$MODDIR/bin/slots.sh" 2>/dev/null | tr '{' '\n' | grep -oE '"name":"[^"]*"' | sed 's/"name":"//; s/"$//'); do
    p="/system/fonts/$n"
    [ -e "$p" ] || continue
    mount 2>/dev/null | grep -q " $p " && umount "$p" 2>/dev/null
done

# 3. HyperOS overlay 链尾
THEME=/data/system/theme/fonts/Roboto-Regular.ttf
mount 2>/dev/null | grep -q " $THEME " && umount "$THEME" 2>/dev/null
[ -f "$MODDIR/backup/Roboto-Regular.ttf" ] && cp -f "$MODDIR/backup/Roboto-Regular.ttf" "$THEME" 2>/dev/null

# 4. 清生成目录与状态
rm -rf "$MODDIR/system/fonts" 2>/dev/null
rm -f "$MODDIR/config/current" "$MODDIR/config/current.new" "$MODDIR/config/current.disabled" \
      "$MODDIR/config/applied" "$MODDIR/config/slot_count" "$MODDIR/config/bind_count" \
      "$MODDIR/config/booting" 2>/dev/null

log "已还原"
echo '{"ok":true,"restored":true,"reboot":true}'
exit 0
