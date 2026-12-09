#!/system/bin/sh
# OmniFont - 挂载执行层（被 post-fs-data / apply 共用）
# 读 config/current，把字体挂到 overlay 链尾与直读槽位

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
CONF="$MODDIR/config/current"
LOG="$MODDIR/omnifont.log"

log() { echo "[$(date '+%H:%M:%S')] $*" >> "$LOG" 2>/dev/null; }

[ -f "$CONF" ] || { log "无配置文件"; exit 1; }

FONT_NAME=$(cat "$CONF" 2>/dev/null | tr -d '\r\n ')
FONT="$MODDIR/fonts/$FONT_NAME"
[ -f "$FONT" ] || { log "字体不存在: $FONT_NAME"; exit 1; }

# 魔数校验
case "$(od -An -tx1 -N4 "$FONT" 2>/dev/null | tr -d ' \n')" in
    00010000|4f54544f|74746366|74727565) ;;
    *) log "魔数无效: $FONT_NAME"; exit 1 ;;
esac

# ---------- 1. overlay 链尾 ----------
THEME_DIR=/data/system/theme/fonts
TARGET="$THEME_DIR/Roboto-Regular.ttf"
mkdir -p "$THEME_DIR" 2>/dev/null

if [ -f "$TARGET" ] && [ ! -L "$TARGET" ] && [ ! -f "$MODDIR/backup/Roboto-Regular.ttf" ]; then
    mkdir -p "$MODDIR/backup"
    cp -f "$TARGET" "$MODDIR/backup/Roboto-Regular.ttf" 2>/dev/null && log "已备份原字体"
fi

mount | grep -q " $TARGET " && umount "$TARGET" 2>/dev/null
if mount --bind "$FONT" "$TARGET" 2>/dev/null; then
    log "overlay 挂载: $FONT_NAME"
else
    cp -f "$FONT" "$TARGET" 2>/dev/null && log "overlay 复制: $FONT_NAME"
fi

WEBVIEW=/data/system/fonts/theme_webview
[ -d "$WEBVIEW" ] && { [ -e "$WEBVIEW/Roboto-Regular.ttf" ] || ln -sf "$TARGET" "$WEBVIEW/Roboto-Regular.ttf" 2>/dev/null; }

# ---------- 2. 直读槽位 ----------
EXT="${FONT_NAME##*.}"
case "$EXT" in
    ttf|TTF) SLOT_EXT=".ttf" ;;
    ttc|TTC) SLOT_EXT=".ttc" ;;
    otf|OTF) SLOT_EXT=".otf" ;;
    *) SLOT_EXT=".ttf" ;;
esac

count=0
for slot in MiSansVF_Overlay.ttf Roboto-Regular.ttf NotoSansCJK-Regular.ttc NotoSerifCJK-Regular.ttc DroidSansMono.ttf; do
    case "$slot" in
        *"$SLOT_EXT") ;;
        *) continue ;;          # 扩展名不符则跳过
    esac
    [ -e "/system/fonts/$slot" ] || continue
    # 软链槽位指向 overlay 链尾，已由上面挂载覆盖，跳过避免重复
    [ -L "/system/fonts/$slot" ] && continue

    mount | grep -q " /system/fonts/$slot " && umount "/system/fonts/$slot" 2>/dev/null
    if mount --bind "$FONT" "/system/fonts/$slot" 2>/dev/null; then
        count=$((count+1))
        log "槽位: $slot"
    fi
done

echo "$count" > "$MODDIR/config/slot_count" 2>/dev/null
log "挂载完成: $FONT_NAME (槽位 $count)"
echo "{\"ok\":true,\"applied\":\"$FONT_NAME\",\"slots\":$count}"
exit 0
