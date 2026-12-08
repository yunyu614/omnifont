#!/system/bin/sh
# OmniFont - late_start 兜底（post-fs-data 时 /data 可能未完全就绪）

MODDIR=$(cd "${0%/*}" 2>/dev/null && pwd || pwd)
CONF="$MODDIR/config/current"
LOG="$MODDIR/omnifont.log"

[ -f "$CONF" ] || exit 0
FONT_NAME=$(cat "$CONF" 2>/dev/null | tr -d '\r\n ')
[ -n "$FONT_NAME" ] || exit 0
FONT="$MODDIR/fonts/$FONT_NAME"
[ -f "$FONT" ] || exit 0

TARGET=/data/system/theme/fonts/Roboto-Regular.ttf

# 等待 data 就绪
i=0
while [ $i -lt 20 ]; do
    [ -d /data/system/theme ] && break
    sleep 0.5
    i=$((i+1))
done

# 已挂载则跳过
mount | grep -q " $TARGET " && exit 0

mkdir -p /data/system/theme/fonts 2>/dev/null
mount --bind "$FONT" "$TARGET" 2>/dev/null && echo "[$(date '+%H:%M:%S')] late_start 挂载: $FONT_NAME" >> "$LOG"
exit 0
