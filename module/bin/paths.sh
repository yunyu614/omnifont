#!/system/bin/sh
# OmniFont - 路径定义
#
# 只定义变量，不做任何写操作。
# MODDIR 必须由调用者设置：
#   bin/ 下的脚本 → dirname($0)/..
#   模块根的脚本  → dirname($0)
[ -n "$MODDIR" ] || { echo "OmniFont: MODDIR 未设置" >&2; exit 1; }

FONTS="$MODDIR/fonts"
CONFDIR="$MODDIR/config"
BACKUP="$MODDIR/backup"
TOOLSOUT="$MODDIR/tools-out"
LOG="$MODDIR/omnifont.log"

# 系统主题字体目录（theme_data_file 权限域，SystemUI 可读）
THEME_FONTS=/data/system/theme/fonts
WEBVIEW_DIR=/data/system/fonts/theme_webview
WEBVIEW_TARGET="$WEBVIEW_DIR/Roboto-Regular.ttf"
ORIG_FONT=/system/fonts/MiSansVF.ttf

# 运行状态
CUR="$CONFDIR/current"
CUR_DIS="$CONFDIR/current.disabled"
APPLIED="$CONFDIR/applied"
BOOTING="$CONFDIR/booting"
MD5FILE="$CONFDIR/font.md5"
WEBVIEW_ORIG="$CONFDIR/webview-orig"
