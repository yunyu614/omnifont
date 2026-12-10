#!/system/bin/sh
# OmniFont - 卸载清理
#
# 缺陷修复记录（18）：
#   恢复 theme 链之后必须验证，失败写日志；
#   不用 exit 终止父进程（同 customize.sh 的理由）。

if [ -z "$MODDIR" ] || [ ! -d "$MODDIR" ]; then
    if [ -n "$MODPATH" ] && [ -d "$MODPATH" ]; then
        MODDIR="$MODPATH"
    else
        MODDIR=${0%/*}
        [ -d "$MODDIR" ] || MODDIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
        [ -d "$MODDIR" ] || MODDIR=$(pwd)
    fi
fi

CONFDIR="$MODDIR/config"
LOG="$MODDIR/omnifont.log"
log() { printf '[%s] [UNINSTALL] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >> "$LOG" 2>/dev/null; }

WEBVIEW=/data/system/fonts/theme_webview/Roboto-Regular.ttf
THEME_FONT=/data/system/theme/fonts/Roboto-Regular.ttf
BACKUP="$MODDIR/backup/theme-orig"

# ---- 1. 仅在存在原始备份清单时恢复主题文件 ----
# 没有 meta.txt 不能推断原文件不存在；保留系统现状，避免卸载时误删。
if [ -f "$BACKUP/meta.txt" ]; then
    RESTORE_RESULT=$(MODDIR="$MODDIR" sh "$MODDIR/mount/backend/theme_copy.sh" rollback 2>&1)
    case "$RESTORE_RESULT" in
        *'"ok":true'*) log "主题字体恢复已确认: $RESTORE_RESULT" ;;
        *)
            log "警告：主题字体恢复未确认成功: $RESTORE_RESULT"
            # Root manager may delete MODDIR immediately after this hook.
            # Preserve the original snapshot outside the module for manual recovery.
            RECOVERY_ROOT="/data/adb/omnifont/recovery"
            RECOVERY_DIR="$RECOVERY_ROOT/theme-orig-$(date '+%s')"
            if mkdir -p "$RECOVERY_DIR" 2>/dev/null &&
               cp -p "$BACKUP"/* "$RECOVERY_DIR/" 2>/dev/null; then
                chmod 0700 "$RECOVERY_ROOT" "$RECOVERY_DIR" 2>/dev/null
                chmod 0600 "$RECOVERY_DIR"/* 2>/dev/null
                log "原始主题备份已保留在模块外: $RECOVERY_DIR"
            else
                log "严重警告：无法将主题备份复制到模块外，原备份仍位于 $BACKUP"
            fi
            ;;
    esac
else
    log "无主题备份元数据，跳过系统主题文件与 WebView 链修改"
fi

# ---- 2. 验证当前状态（只读）----
if [ -e "$WEBVIEW" ] || [ -L "$WEBVIEW" ]; then
    log "webview 当前: $(readlink "$WEBVIEW" 2>/dev/null || echo '[普通文件]')"
else
    log "webview 当前不存在"
fi

# ---- 4. 清理所有分区的模块挂载结构与临时产物 ----
# 必须先走后端 rollback；仅删除 system/ 会把 product/system_ext 等软链留在模块中。
sh "$MODDIR/mount/backend/magic_mount.sh" rollback >/dev/null 2>&1
sh "$MODDIR/mount/backend/standalone_bind.sh" rollback >/dev/null 2>&1
rm -rf "$MODDIR/system" "$MODDIR/tools-out" 2>/dev/null
rm -f "$MODDIR/webroot/preview"/* 2>/dev/null

# ---- 5. 清理运行状态（字体库 fonts/ 保留）----
rm -f "$CONFDIR/current" "$CONFDIR/current.new" "$CONFDIR/current.disabled" \
      "$CONFDIR/cjk" "$CONFDIR/latin" "$CONFDIR/level" \
      "$CONFDIR/applied" "$CONFDIR/booting" "$CONFDIR/boot-state" \
      "$CONFDIR/boot-ok" "$CONFDIR/font.md5" "$CONFDIR/late-failed" 2>/dev/null

log "卸载完成"
return 0 2>/dev/null || exit 0
