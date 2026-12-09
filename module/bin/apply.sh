#!/system/bin/sh
# OmniFont - 应用字体
# 用法: sh bin/apply.sh <字体文件名>

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
NAME="$1"

[ -n "$NAME" ] || { echo '{"ok":false,"error":"缺少字体文件名"}'; exit 1; }

case "$NAME" in
    */*|..*) echo '{"ok":false,"error":"非法文件名"}'; exit 1 ;;
esac

FONT="$MODDIR/fonts/$NAME"
[ -f "$FONT" ] || { echo '{"ok":false,"error":"字体不存在"}'; exit 1; }

# 魔数校验
case "$(od -An -tx1 -N4 "$FONT" 2>/dev/null | tr -d ' \n')" in
    00010000|4f54544f|74746366|74727565) ;;
    *) echo '{"ok":false,"error":"不是有效的字体文件"}'; exit 1 ;;
esac

# 原子写入配置：先写临时文件再 mv
mkdir -p "$MODDIR/config"
printf '%s' "$NAME" > "$MODDIR/config/current.new" && mv -f "$MODDIR/config/current.new" "$MODDIR/config/current"

# 立即生效
sh "$MODDIR/bin/mount.sh"
exit $?
