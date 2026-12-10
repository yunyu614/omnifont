#!/system/bin/sh
# OmniFont - 恢复原始字体（薄封装）

MODDIR=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
[ -n "$MODDIR" ] || MODDIR=$(pwd)
CONFDIR="$MODDIR/config"

# 先按事务记录清理所有分区的模块软链，再清理 system 手动覆盖目录。
sh "$MODDIR/mount/backend/magic_mount.sh" rollback >/dev/null 2>&1
rm -rf "$MODDIR/system" 2>/dev/null
mkdir -p "$MODDIR/system/fonts" 2>/dev/null

# 恢复统一走 theme_copy 的 rollback（备份优先，无备份不猜路径）
MODDIR="$MODDIR" sh "$MODDIR/mount/backend/theme_copy.sh" rollback 2>/dev/null |
    sed 's/^/theme: /' 2>/dev/null >/dev/null || true

rm -f "$CONFDIR/current" "$CONFDIR/current.disabled" "$CONFDIR/cjk" "$CONFDIR/latin" \
      "$CONFDIR/applied" "$CONFDIR/booting" "$CONFDIR/boot-state" "$CONFDIR/font.md5" 2>/dev/null

echo '{"ok":true,"restored":true,"reboot":true}'
