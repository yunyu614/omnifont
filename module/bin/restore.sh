#!/system/bin/sh
# OmniFont - 恢复原始字体（薄封装）

MODDIR=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
[ -n "$MODDIR" ] || MODDIR=$(pwd)
CONFDIR="$MODDIR/config"

# 清生成目录
rm -rf "$MODDIR/system" 2>/dev/null
mkdir -p "$MODDIR/system/fonts" 2>/dev/null

# 恢复统一走 theme_copy 的 rollback（备份优先，无备份不猜路径）
MODDIR="$MODDIR" sh "$MODDIR/mount/backend/theme_copy.sh" rollback 2>/dev/null |
    sed 's/^/theme: /' 2>/dev/null >/dev/null || true

rm -f "$CONFDIR/current" "$CONFDIR/current.disabled" "$CONFDIR/cjk" "$CONFDIR/latin" \
      "$CONFDIR/applied" "$CONFDIR/booting" "$CONFDIR/boot-state" "$CONFDIR/font.md5" 2>/dev/null

echo '{"ok":true,"restored":true,"reboot":true}'
