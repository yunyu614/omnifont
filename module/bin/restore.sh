#!/system/bin/sh
# OmniFont - 恢复原始字体
#
# 删掉主题字体目录里的文件，把 theme_webview 指回系统默认。

MODDIR=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
[ -n "$MODDIR" ] || MODDIR=$(pwd)
. "$MODDIR/bin/paths.sh" 2>/dev/null

rm -f "$THEME_FONTS/Roboto-Regular.ttf" "$THEME_FONTS/Roboto-Regular.ttf.tmp" 2>/dev/null

# 恢复 webview 原始指向
if [ -f "$WEBVIEW_ORIG" ]; then
    ORIG=$(cat "$WEBVIEW_ORIG" 2>/dev/null)
    [ -n "$ORIG" ] && rm -f "$WEBVIEW_TARGET" 2>/dev/null && ln -sf "$ORIG" "$WEBVIEW_TARGET" 2>/dev/null
else
    rm -f "$WEBVIEW_TARGET" 2>/dev/null
    ln -sf "$ORIG_FONT" "$WEBVIEW_TARGET" 2>/dev/null
fi

rm -f "$CUR" "$CUR_DIS" "$APPLIED" "$MD5FILE" "$BOOTING" 2>/dev/null

echo '{"ok":true,"restored":true,"reboot":true}'
