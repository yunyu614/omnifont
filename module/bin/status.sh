#!/system/bin/sh
# OmniFont - 状态查询（JSON）

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
CONF="$MODDIR/config/current"

esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/\\t/g'; }
jstr() { printf '"%s"' "$(esc "$1")"; }

CUR=""
[ -f "$CONF" ] && CUR=$(cat "$CONF" 2>/dev/null | tr -d '\r\n ')

# 槽位统计
GEN=0
[ -d "$MODDIR/system/fonts" ] && GEN=$(ls "$MODDIR/system/fonts" 2>/dev/null | wc -l | tr -d ' ')
BIND=$(cat "$MODDIR/config/bind_count" 2>/dev/null || echo 0)

# 生效判定：任一路径上文件内容与用户字体一致
MOUNTED=false
if [ -n "$CUR" ] && [ -f "$MODDIR/fonts/$CUR" ]; then
    F="$MODDIR/fonts/$CUR"
    for p in /system/fonts/MiSansVF_Overlay.ttf /system/fonts/Roboto-Regular.ttf /system/fonts/NotoSansCJK-Regular.ttc /data/system/theme/fonts/Roboto-Regular.ttf; do
        [ -e "$p" ] || continue
        s1=$(stat -Lc %s "$F" 2>/dev/null || echo -1)
        s2=$(stat -Lc %s "$p" 2>/dev/null || echo -2)
        if [ "$s1" = "$s2" ]; then
            h1=$(dd if="$F" bs=4096 count=1 2>/dev/null | md5sum | cut -d' ' -f1)
            h2=$(dd if="$p" bs=4096 count=1 2>/dev/null | md5sum | cut -d' ' -f1)
            [ "$h1" = "$h2" ] && { MOUNTED=true; break; }
        fi
    done
fi

PROTECT=false
[ -f "$MODDIR/config/booting" ] && PROTECT=true
DISABLED=false
[ -f "$MODDIR/config/current.disabled" ] && DISABLED=true

ENVJSON=$(sh "$MODDIR/bin/env.sh" json 2>/dev/null)
[ -z "$ENVJSON" ] && ENVJSON='{"manager":"Unknown","metamodule":false}'
ENVBODY=$(printf '%s' "$ENVJSON" | sed 's/^{//; s/}$//')

printf '{"ok":true,"module":%s,"current":%s,"applied":%s,"mounted":%s,"slots":%s,"binds":%s,"protect":%s,"autoDisabled":%s,%s,"fonts":[' \
    "$(jstr "$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -1)")" \
    "$(jstr "$CUR")" \
    "$([ -n "$CUR" ] && [ -f "$MODDIR/fonts/$CUR" ] && echo true || echo false)" \
    "$MOUNTED" "$GEN" "$BIND" "$PROTECT" "$DISABLED" "$ENVBODY"

FIRST=1
for f in "$MODDIR"/fonts/*.ttf "$MODDIR"/fonts/*.otf "$MODDIR"/fonts/*.ttc; do
    [ -f "$f" ] || continue
    n=$(basename "$f")
    s=$(stat -c %s "$f" 2>/dev/null || echo 0)
    a=false
    [ "$n" = "$CUR" ] && a=true
    [ $FIRST -eq 1 ] || printf ','
    printf '{"name":%s,"size":%s,"active":%s}' "$(jstr "$n")" "$s" "$a"
    FIRST=0
done
printf ']}\n'
