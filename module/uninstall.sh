#!/system/bin/sh
# OmniFont - 卸载清理
#
# 必须做：恢复系统字体、清理本模块的挂载痕迹。
# 不得做：删除非本模块拥有的文件。

MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
[ -d "$MODDIR" ] || MODDIR=$(pwd)

CONFDIR="$MODDIR/config"

# 1. 恢复 theme_webview 原始指向
if [ -f "$CONFDIR/webview-orig" ]; then
    ORIG=$(cat "$CONFDIR/webview-orig" 2>/dev/null)
    [ -n "$ORIG" ] && {
        rm -f /data/system/fonts/theme_webview/Roboto-Regular.ttf 2>/dev/null
        ln -sf "$ORIG" /data/system/fonts/theme_webview/Roboto-Regular.ttf 2>/dev/null
    }
else
    rm -f /data/system/fonts/theme_webview/Roboto-Regular.ttf 2>/dev/null
    ln -sf /system/fonts/MiSansVF.ttf /data/system/fonts/theme_webview/Roboto-Regular.ttf 2>/dev/null
fi

# 2. 清理本模块写入主题字体目录的文件
rm -f /data/system/theme/fonts/Roboto-Regular.ttf /data/system/theme/fonts/Roboto-Regular.ttf.tmp 2>/dev/null

# 3. 清理生成目录与临时产物
rm -rf "$MODDIR/system" "$MODDIR/tools-out" 2>/dev/null
rm -f "$MODDIR/webroot/preview"/* 2>/dev/null
rm -f "$MODDIR/omnifont.log" "$MODDIR/omnifont.log.old" 2>/dev/null

# 4. 清理运行状态（fonts/ 用户字体库保留）
rm -f "$CONFDIR/current" "$CONFDIR/current.new" "$CONFDIR/current.disabled" \
      "$CONFDIR/cjk" "$CONFDIR/latin" "$CONFDIR/level" \
      "$CONFDIR/applied" "$CONFDIR/booting" "$CONFDIR/boot-state" \
      "$CONFDIR/boot-ok" "$CONFDIR/font.md5" 2>/dev/null

exit 0
