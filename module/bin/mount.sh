#!/system/bin/sh
# OmniFont - 应用字体（薄封装，走 engine/mount-engine.sh）
#
# 用法：sh mount.sh [字体名]
# 无参时读 config/current。

MODDIR=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
[ -n "$MODDIR" ] || MODDIR=$(pwd)
export MODDIR

FONT_NAME="$1"
if [ -n "$FONT_NAME" ]; then
    mkdir -p "$MODDIR/config" 2>/dev/null
    printf '%s' "$FONT_NAME" > "$MODDIR/config/current" 2>/dev/null
fi

exec sh "$MODDIR/engine/mount-engine.sh"
