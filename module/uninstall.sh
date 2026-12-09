#!/system/bin/sh
# OmniFont - 卸载清理
#
# 缺陷修复记录（18）：
#   恢复 theme 链之后必须验证，失败写日志；
#   不用 exit 终止父进程（同 customize.sh 的理由）。

if [ -z "$MODDIR" ] || [ ! -d "$MODDIR" ]; then
    MODDIR=${0%/*}
    [ -d "$MODDIR" ] || MODDIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
    [ -d "$MODDIR" ] || MODDIR=$(pwd)
fi

CONFDIR="$MODDIR/config"
LOG="$MODDIR/omnifont.log"
log() { printf '[%s] [UNINSTALL] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >> "$LOG" 2>/dev/null; }

WEBVIEW=/data/system/fonts/theme_webview/Roboto-Regular.ttf
THEME_FONT=/data/system/theme/fonts/Roboto-Regular.ttf
ORIG=/system/fonts/MiSansVF.ttf

# ---- 1. 恢复 theme_webview 原始指向 ----
ORIG_TARGET=""
[ -f "$CONFDIR/webview-orig" ] && ORIG_TARGET=$(cat "$CONFDIR/webview-orig" 2>/dev/null)
[ -n "$ORIG_TARGET" ] || ORIG_TARGET="$ORIG"

rm -f "$WEBVIEW" 2>/dev/null
ln -sf "$ORIG_TARGET" "$WEBVIEW" 2>/dev/null

# ---- 2. 验证恢复结果 ----
CUR=$(readlink "$WEBVIEW" 2>/dev/null)
if [ "$CUR" = "$ORIG_TARGET" ]; then
    log "theme 链已恢复: $ORIG_TARGET"
else
    log "警告: theme 链恢复后指向 $CUR（期望 $ORIG_TARGET）"
fi

# 验证目标可读
if [ ! -e "$ORIG_TARGET" ]; then
    log "警告: 恢复目标不存在: $ORIG_TARGET"
fi

# ---- 3. 清理本模块写入的主题字体 ----
rm -f "$THEME_FONT" "$THEME_FONT.tmp" 2>/dev/null

# ---- 4. 清理生成目录与临时产物 ----
rm -rf "$MODDIR/system" "$MODDIR/tools-out" 2>/dev/null
rm -f "$MODDIR/webroot/preview"/* 2>/dev/null

# ---- 5. 清理运行状态（字体库 fonts/ 保留）----
rm -f "$CONFDIR/current" "$CONFDIR/current.new" "$CONFDIR/current.disabled" \
      "$CONFDIR/cjk" "$CONFDIR/latin" "$CONFDIR/level" \
      "$CONFDIR/applied" "$CONFDIR/booting" "$CONFDIR/boot-state" \
      "$CONFDIR/boot-ok" "$CONFDIR/font.md5" "$CONFDIR/late-failed" 2>/dev/null

log "卸载完成"
return 0 2>/dev/null || exit 0
