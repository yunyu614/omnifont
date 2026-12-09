#!/system/bin/sh
# OmniFont - 状态查询（JSON）

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
CONF="$MODDIR/config/current"
TARGET=/data/system/theme/fonts/Roboto-Regular.ttf

esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/\\t/g'; }

CUR=""
[ -f "$CONF" ] && CUR=$(cat "$CONF" 2>/dev/null | tr -d '\r\n ')

# 挂载统计：overlay + 直读槽位
MOUNTED=false
SLOTS=0
mount 2>/dev/null | grep -q " $TARGET " && MOUNTED=true
for slot in MiSansVF_Overlay.ttf Roboto-Regular.ttf NotoSansCJK-Regular.ttc NotoSerifCJK-Regular.ttc DroidSansMono.ttf; do
    mount 2>/dev/null | grep -q " /system/fonts/$slot " && SLOTS=$((SLOTS+1))
done

TSIZE=0
[ -f "$TARGET" ] && TSIZE=$(stat -c %s "$TARGET" 2>/dev/null || echo 0)

# 开机保护状态
PROTECT=false
[ -f "$MODDIR/config/booting" ] && PROTECT=true
DISABLED=false
[ -f "$MODDIR/config/current.disabled" ] && DISABLED=true

printf '{"ok":true,"module":"%s","current":"%s","applied":%s,"mounted":%s,"slots":%s,"targetSize":%s,"protect":%s,"autoDisabled":%s,"fonts":[' \
    "$(esc "$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -1)")" \
    "$(esc "$CUR")" \
    "$([ -n "$CUR" ] && [ -f "$MODDIR/fonts/$CUR" ] && echo true || echo false)" \
    "$MOUNTED" "$SLOTS" "$TSIZE" "$PROTECT" "$DISABLED"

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
