#!/system/bin/sh
# OmniFont - post-fs-data（系统极早期）
#
# 【方案】复制字体，不 bind。
#   bind mount 的源在 /data/adb/modules（adb_data_file），SystemUI 读会被
#   SELinux 拒绝 → 卡开机。复制到 /data/system/theme/fonts/（theme_data_file）
#   再让 theme_webview 的软链指过去，权限域天然正确。
#
# 【铁律】这个阶段极早期，只做必要的事，全部容错，绝不 exit 非 0。

MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=$(pwd)

CONFDIR="$MODDIR/config"
LOG="$MODDIR/omnifont.log"
log() { echo "[$(date '+%m-%d %H:%M')] $*" >> "$LOG" 2>/dev/null; }

# 日志轮转
[ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 65536 ] && mv -f "$LOG" "$LOG.old" 2>/dev/null

FONT_NAME=""
[ -f "$CONFDIR/current" ] && FONT_NAME=$(cat "$CONFDIR/current" 2>/dev/null | tr -d '\r\n ')
[ -n "$FONT_NAME" ] || exit 0

FONT="$MODDIR/fonts/$FONT_NAME"
[ -f "$FONT" ] || { log "字体不存在: $FONT_NAME"; exit 0; }

# 魔数校验（坏字体直接不碰系统）
case "$(od -An -tx1 -N4 "$FONT" 2>/dev/null | tr -d ' \n')" in
    00010000|4f54544f|74746366|74727565) ;;
    *) log "魔数无效，跳过: $FONT_NAME"; exit 0 ;;
esac

THEME_DIR=/data/system/theme/fonts
TARGET="$THEME_DIR/Roboto-Regular.ttf"
WEBVIEW=/data/system/fonts/theme_webview/Roboto-Regular.ttf
ORIG=/system/fonts/MiSansVF.ttf

# ---- 上次开机没走完 → 撤回 ----
if [ -f "$CONFDIR/booting" ]; then
    log "上次开机未完成，撤回"
    rm -f "$TARGET" 2>/dev/null
    ln -sf "$ORIG" "$WEBVIEW" 2>/dev/null
    mv -f "$CONFDIR/current" "$CONFDIR/current.disabled" 2>/dev/null
    rm -f "$CONFDIR/booting" "$CONFDIR/font.md5"
    exit 0
fi

# ---- 记录 theme_webview 原始指向（首次）----
if [ ! -f "$CONFDIR/webview-orig" ] && [ -L "$WEBVIEW" ]; then
    readlink "$WEBVIEW" > "$CONFDIR/webview-orig" 2>/dev/null
fi

# ---- 写开机标记 ----
mkdir -p "$CONFDIR" "$THEME_DIR" 2>/dev/null
date '+%s' > "$CONFDIR/booting" 2>/dev/null

# ---- 复制（md5 没变就跳过，省 IO）----
HASH=$(md5sum "$FONT" 2>/dev/null | cut -d' ' -f1)
STORED=""
[ -f "$CONFDIR/font.md5" ] && STORED=$(cat "$CONFDIR/font.md5" 2>/dev/null)

if [ -n "$HASH" ] && { [ "$HASH" != "$STORED" ] || [ ! -f "$TARGET" ]; }; then
    cp -f "$FONT" "$TARGET.tmp" 2>/dev/null && mv -f "$TARGET.tmp" "$TARGET" 2>/dev/null && \
        echo "$HASH" > "$CONFDIR/font.md5" 2>/dev/null
    log "复制: $FONT_NAME"
fi

# ---- 修 theme_webview 链（必须先确认字体文件真的存在）----
if [ ! -f "$TARGET" ]; then
    log "字体文件缺失，保持原链不动"
    exit 0
fi
if [ -L "$WEBVIEW" ]; then
    CUR=$(readlink "$WEBVIEW" 2>/dev/null)
    [ "$CUR" = "$TARGET" ] || { rm -f "$WEBVIEW" 2>/dev/null; ln -sf "$TARGET" "$WEBVIEW" 2>/dev/null; }
elif [ -f "$WEBVIEW" ]; then
    rm -f "$WEBVIEW" 2>/dev/null
    ln -sf "$TARGET" "$WEBVIEW" 2>/dev/null
fi

echo "$FONT_NAME" > "$CONFDIR/applied" 2>/dev/null
log "完成: $FONT_NAME"
exit 0
