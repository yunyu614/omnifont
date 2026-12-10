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
BACKUP="$MODDIR/backup/theme-orig"

# ---- 1. 优先用备份恢复原始主题字体（不猜路径）----
if [ -f "$BACKUP/Roboto-Regular.ttf" ]; then
    cp -f "$BACKUP/Roboto-Regular.ttf" "$THEME_FONT" 2>/dev/null &&         log "已从备份恢复原始主题字体" || log "警告: 备份恢复失败"
    rm -f "$THEME_FONT.tmp" 2>/dev/null
else
    # 没有备份 = 原始状态本来就没有这个文件，删掉我们自己创建的那份
    if [ -f "$THEME_FONT" ]; then
        rm -f "$THEME_FONT" "$THEME_FONT.tmp" 2>/dev/null
        log "无原始备份，已移除本模块创建的主题字体"
    fi
fi

# ---- 2. 恢复 theme_webview ----
if [ -f "$BACKUP/webview-file.bak" ]; then
    rm -f "$WEBVIEW" 2>/dev/null
    cp -f "$BACKUP/webview-file.bak" "$WEBVIEW" 2>/dev/null && log "已恢复 webview 原始文件"
else
    ORIG_TARGET=""
    [ -f "$BACKUP/webview-link.txt" ] && ORIG_TARGET=$(cat "$BACKUP/webview-link.txt" 2>/dev/null)
    [ -n "$ORIG_TARGET" ] || [ -f "$CONFDIR/webview-orig" ] && ORIG_TARGET=$(cat "$CONFDIR/webview-orig" 2>/dev/null)
    if [ -n "$ORIG_TARGET" ]; then
        rm -f "$WEBVIEW" 2>/dev/null
        ln -sf "$ORIG_TARGET" "$WEBVIEW" 2>/dev/null
        log "theme 链已恢复: $ORIG_TARGET"
    else
        # 无任何原始记录：只移除我们创建的链接，不猜系统路径
        if [ -L "$WEBVIEW" ]; then
            rm -f "$WEBVIEW" 2>/dev/null
            log "无原始记录，已移除本模块创建的 webview 链接"
        fi
    fi
fi

# ---- 3. 验证 ----
if [ -e "$WEBVIEW" ] || [ -L "$WEBVIEW" ]; then
    log "webview 当前: $(readlink "$WEBVIEW" 2>/dev/null || echo '[普通文件]')"
else
    log "webview 已移除（无原始记录）"
fi

# ---- 4. 清理所有分区的模块挂载结构与临时产物 ----
# 必须先走后端 rollback；仅删除 system/ 会把 product/system_ext 等软链留在模块中。
sh "$MODDIR/mount/backend/magic_mount.sh" rollback >/dev/null 2>&1
rm -rf "$MODDIR/system" "$MODDIR/tools-out" 2>/dev/null
rm -f "$MODDIR/webroot/preview"/* 2>/dev/null

# ---- 5. 清理运行状态（字体库 fonts/ 保留）----
rm -f "$CONFDIR/current" "$CONFDIR/current.new" "$CONFDIR/current.disabled" \
      "$CONFDIR/cjk" "$CONFDIR/latin" "$CONFDIR/level" \
      "$CONFDIR/applied" "$CONFDIR/booting" "$CONFDIR/boot-state" \
      "$CONFDIR/boot-ok" "$CONFDIR/font.md5" "$CONFDIR/late-failed" 2>/dev/null

log "卸载完成"
return 0 2>/dev/null || exit 0
