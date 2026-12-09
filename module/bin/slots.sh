#!/system/bin/sh
# OmniFont - 槽位列表（薄封装，走 engine/classifier.sh）
MODDIR=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
[ -n "$MODDIR" ] || MODDIR=$(pwd)
export MODDIR
exec sh "$MODDIR/engine/classifier.sh"
