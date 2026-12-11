#!/system/bin/sh
# OmniFont - 恢复原始字体（薄封装）

MODDIR=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
[ -n "$MODDIR" ] || MODDIR=$(pwd)
CONFDIR="$MODDIR/config"

# Generic cleanup has no ownership proof for the Xiaomi runtime overlay.
if ! . "$MODDIR/core/xiaomi/legacy-boot-gate.sh" 2>/dev/null || ! ofx_legacy_boot_allowed; then
    printf '%s\n' '{"ok":false,"code":"LEGACY_RESTORE_LOCKED","error":"此设备不允许运行通用恢复；请使用小米专用诊断与恢复入口。"}'
    exit 1
fi

# Roll back owned systemless mounts first. If either backend cannot confirm
# success, preserve the module payload and transaction for a later recovery.
MAGIC_OUT=$(sh "$MODDIR/mount/backend/magic_mount.sh" rollback 2>/dev/null)
case "$MAGIC_OUT" in
    *'"ok":true'*) ;;
    *) [ -n "$MAGIC_OUT" ] && printf '%s\n' "$MAGIC_OUT" || echo '{"ok":false,"error":"magic_mount 回滚失败；已保留恢复文件"}'
       exit 1 ;;
esac
BIND_OUT=$(sh "$MODDIR/mount/backend/standalone_bind.sh" rollback 2>/dev/null)
case "$BIND_OUT" in
    *'"ok":true'*) ;;
    *) [ -n "$BIND_OUT" ] && printf '%s\n' "$BIND_OUT" || echo '{"ok":false,"error":"standalone_bind 回滚失败；已保留恢复文件"}'
       exit 1 ;;
esac
rm -rf "$MODDIR/system" 2>/dev/null
mkdir -p "$MODDIR/system/fonts" 2>/dev/null

# 恢复统一走 theme_copy 的 rollback（备份优先，无备份不猜路径）。
THEME_OUT=$(MODDIR="$MODDIR" sh "$MODDIR/mount/backend/theme_copy.sh" rollback 2>/dev/null)
case "$THEME_OUT" in
    *'"ok":true'*) ;;
    *)
        [ -n "$THEME_OUT" ] && printf '%s\n' "$THEME_OUT" || echo '{"ok":false,"error":"主题字体恢复失败且后端无输出"}'
        exit 1
        ;;
esac

rm -f "$CONFDIR/current" "$CONFDIR/current.new" "$CONFDIR/current.disabled" \
      "$CONFDIR/cjk" "$CONFDIR/cjk.new" "$CONFDIR/latin" "$CONFDIR/latin.new" \
      "$CONFDIR/previous" "$CONFDIR/manual" "$CONFDIR/applied" "$CONFDIR/booting" \
      "$CONFDIR/boot-state" "$CONFDIR/font.md5" "$CONFDIR/mount-txn" \
      "$CONFDIR/xiaomi-runtime-overlay.state" 2>/dev/null

echo '{"ok":true,"restored":true,"reboot":true}'
