#!/system/bin/sh
# OmniFont - 状态查询（JSON 输出）
# 供 APK 与 WebUI 调用：sh bin/status.sh

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
CONF="$MODDIR/config/current"
TARGET=/data/system/theme/fonts/Roboto-Regular.ttf

# JSON 字符串转义
esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/\\t/g'; }

CUR=""
[ -f "$CONF" ] && CUR=$(cat "$CONF" 2>/dev/null | tr -d '\r\n ')

# 挂载状态
MOUNTED=false
mount 2>/dev/null | grep -q " $TARGET " && MOUNTED=true

# 目标文件大小
TSIZE=0
[ -f "$TARGET" ] && TSIZE=$(stat -c %s "$TARGET" 2>/dev/null || echo 0)

printf '{"ok":true,"module":"%s","current":"%s","applied":%s,"mounted":%s,"targetSize":%s,"fonts":[' \
    "$(esc "$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -1)")" \
    "$(esc "$CUR")" \
    "$([ -n "$CUR" ] && [ -f "$MODDIR/fonts/$CUR" ] && echo true || echo false)" \
    "$MOUNTED" "$TSIZE"

FIRST=1
for f in "$MODDIR"/fonts/*.ttf "$MODDIR"/fonts/*.otf "$MODDIR"/fonts/*.ttc; do
    [ -f "$f" ] || continue
    n=$(basename "$f")
    s=$(stat -c %s "$f" 2>/dev/null || echo 0)
    a=false
    [ "$n" = "$CUR" ] && a=true
    [ $FIRST -eq 1 ] || printf ','
    printf '{"name":"%s","size":%s,"active":%s}' "$(esc "$n")" "$s" "$a"
    FIRST=0
done
printf ']}\n'
