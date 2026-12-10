#!/system/bin/sh
# OmniFont - 恢复原始字体（薄封装）

MODDIR=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
[ -n "$MODDIR" ] || MODDIR=$(pwd)
CONFDIR="$MODDIR/config"

# 先按事务记录清理所有分区的模块软链，再清理 system 手动覆盖目录。
sh "$MODDIR/mount/backend/magic_mount.sh" rollback >/dev/null 2>&1
sh "$MODDIR/mount/backend/standalone_bind.sh" rollback >/dev/null 2>&1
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
      "$CONFDIR/boot-state" "$CONFDIR/font.md5" "$CONFDIR/mount-txn" 2>/dev/null

echo '{"ok":true,"restored":true,"reboot":true}'
