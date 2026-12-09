#!/system/bin/sh
# OmniFont - 卸载清理
#
# 同样不允许失败：卸载时脚本报错会让管理器认为卸载不完整。
# 只清模块内的生成物，字体保留（vault 里还有一份）。

MODDIR=""
case "$0" in
    /*) MODDIR=$(dirname "$0" 2>/dev/null) ;;
esac
[ -d "$MODDIR" ] || MODDIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
[ -d "$MODDIR" ] || MODDIR=$(pwd 2>/dev/null)
[ -d "$MODDIR" ] || exit 0

CONFDIR="$MODDIR/config"

# 生成目录与临时产物
rm -rf "$MODDIR/system" 2>/dev/null
rm -rf "$MODDIR/tools-out" 2>/dev/null
rm -f "$MODDIR/webroot/preview"/* 2>/dev/null
rm -f "$MODDIR/omnifont.log" 2>/dev/null

# 运行状态（字体与 vault 备份保留）
rm -f "$CONFDIR/current" "$CONFDIR/current.new" "$CONFDIR/current.disabled" \
      "$CONFDIR/cjk" "$CONFDIR/latin" "$CONFDIR/level" \
      "$CONFDIR/applied" "$CONFDIR/applied_cjk" "$CONFDIR/applied_latin" \
      "$CONFDIR/slot_count" "$CONFDIR/bind_count" "$CONFDIR/booting" \
      "$CONFDIR/from-ttc.ttf" 2>/dev/null

exit 0
