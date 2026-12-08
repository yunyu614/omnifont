#!/system/bin/sh
# OmniFont - 应用字体
# 用法: sh bin/apply.sh <字体文件名>

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
NAME="$1"

[ -n "$NAME" ] || { echo '{"ok":false,"error":"缺少字体文件名"}'; exit 1; }

# 防路径穿越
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

mkdir -p "$MODDIR/config"
printf '%s' "$NAME" > "$MODDIR/config/current.new" && mv -f "$MODDIR/config/current.new" "$MODDIR/config/current"

# 立即生效（当前会话）
TARGET=/data/system/theme/fonts/Roboto-Regular.ttf
mkdir -p /data/system/theme/fonts 2>/dev/null

# 先卸下旧挂载，确保看到真实文件
mount | grep -q " $TARGET " && umount "$TARGET" 2>/dev/null

# 备份原始主题字体（仅首次，必须是未挂载状态）
if [ -f "$TARGET" ] && [ ! -L "$TARGET" ] && [ ! -f "$MODDIR/backup/Roboto-Regular.ttf" ]; then
    mkdir -p "$MODDIR/backup"
    cp -f "$TARGET" "$MODDIR/backup/Roboto-Regular.ttf" 2>/dev/null
fi

mount --bind "$FONT" "$TARGET" 2>/dev/null

echo "{\"ok\":true,\"applied\":\"$NAME\",\"reboot\":true}"
exit 0
