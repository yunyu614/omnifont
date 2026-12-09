#!/system/bin/sh
# OmniFont - 恢复原始字体（薄封装）

MODDIR=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
[ -n "$MODDIR" ] || MODDIR=$(pwd)
CONFDIR="$MODDIR/config"

# 清生成目录
rm -rf "$MODDIR/system" 2>/dev/null
mkdir -p "$MODDIR/system/fonts" 2>/dev/null

# 恢复 theme 链
if [ -f "$CONFDIR/webview-orig" ]; then
    ORIG=$(cat "$CONFDIR/webview-orig" 2>/dev/null)
    [ -n "$ORIG" ] && { rm -f /data/system/fonts/theme_webview/Roboto-Regular.ttf 2>/dev/null; \
                        ln -sf "$ORIG" /data/system/fonts/theme_webview/Roboto-Regular.ttf 2>/dev/null; }
fi
rm -f /data/system/theme/fonts/Roboto-Regular.ttf 2>/dev/null

rm -f "$CONFDIR/current" "$CONFDIR/current.disabled" "$CONFDIR/cjk" "$CONFDIR/latin" \
      "$CONFDIR/applied" "$CONFDIR/booting" "$CONFDIR/boot-state" "$CONFDIR/font.md5" 2>/dev/null

echo '{"ok":true,"restored":true,"reboot":true}'
