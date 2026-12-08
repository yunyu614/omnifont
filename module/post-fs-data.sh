#!/system/bin/sh
# OmniFont - 全局字体挂载
# 基于 HyperOS 官方 overlay 链：
#   /system/fonts/MiSansVF_Overlay.ttf -> /data/system/fonts/theme_webview/Roboto-Regular.ttf
#     -> /data/system/theme/fonts/Roboto-Regular.ttf (真实文件，主题商店写入点)
# 我们 bind mount 到链尾，不动 /system 分区。

MODDIR=$(cd "${0%/*}" 2>/dev/null && pwd || pwd)
CONF="$MODDIR/config/current"
LOG="$MODDIR/omnifont.log"

log() { echo "[$(date '+%H:%M:%S')] $*" >> "$LOG" 2>/dev/null; }

# 日志轮转
[ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 65536 ] && mv -f "$LOG" "$LOG.old" 2>/dev/null

[ -f "$CONF" ] || { log "无配置文件，跳过"; exit 0; }

FONT_NAME=$(cat "$CONF" 2>/dev/null | tr -d '\r\n ')
[ -n "$FONT_NAME" ] || { log "配置为空，跳过"; exit 0; }

FONT="$MODDIR/fonts/$FONT_NAME"
[ -f "$FONT" ] || { log "字体不存在: $FONT"; exit 0; }

# 字体合法性校验（魔数）
case "$(od -An -tx1 -N4 "$FONT" 2>/dev/null | tr -d ' \n')" in
    00010000|4f54544f|74746366|74727565) ;;  # TrueType / OTF / TTC / true
    *) log "字体魔数无效: $FONT_NAME"; exit 0 ;;
esac

THEME_DIR=/data/system/theme/fonts
TARGET="$THEME_DIR/Roboto-Regular.ttf"

mkdir -p "$THEME_DIR" 2>/dev/null

# 备份原始主题字体（仅首次）
if [ -f "$TARGET" ] && [ ! -L "$TARGET" ] && [ ! -f "$MODDIR/backup/Roboto-Regular.ttf" ]; then
    mkdir -p "$MODDIR/backup"
    cp -f "$TARGET" "$MODDIR/backup/Roboto-Regular.ttf" 2>/dev/null && log "已备份原字体"
fi

# 挂载
mount | grep -q " $TARGET " && umount "$TARGET" 2>/dev/null
if mount --bind "$FONT" "$TARGET" 2>/dev/null; then
    log "挂载成功: $FONT_NAME -> $TARGET"
else
    log "bind 失败，尝试复制"
    cp -f "$FONT" "$TARGET" 2>/dev/null && log "复制成功: $FONT_NAME"
fi

# 同步 overlay 链（若软链断链则修复）
WEBVIEW=/data/system/fonts/theme_webview
if [ -d "$WEBVIEW" ]; then
    [ -e "$WEBVIEW/Roboto-Regular.ttf" ] || ln -sf "$TARGET" "$WEBVIEW/Roboto-Regular.ttf" 2>/dev/null
fi

# 记录状态
echo "$FONT_NAME" > "$MODDIR/config/applied" 2>/dev/null
log "完成: $FONT_NAME"
exit 0
