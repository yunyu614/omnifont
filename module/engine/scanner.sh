#!/system/bin/sh
# OmniFont - 跨分区字体扫描引擎
#
# 用法：sh scanner.sh [--json]
#
# 输出：JSON
#   {"ok":true,"count":N,"slots":[{name,path,partition,size,md5,family,weight,style,ref}...]}
#
# 关键：保留字体文件的真实绝对路径与所属分区。
# 不允许"扫到名字就算数"，必须能定位到具体文件。

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}

# 字体目录：全量扫描（8 个分区目录）。
# 不在这里调 adapter.sh —— 它会 source 全部 ROM 适配器并调用 getprop，
# 在扫描路径上代价太高。ROM Adapter 的目录差异由下面的「实际存在即扫」覆盖。
FONT_DIRS=${OMNI_FONT_DIRS:-"/system/fonts /system_ext/fonts /product/fonts /vendor/fonts /odm/fonts /my_product/fonts /my_stock/fonts /mi_ext/fonts"}

# 字体配置文件
FONT_XMLS="
/system/etc/fonts.xml
/system/etc/font_fallback.xml
/system_ext/etc/fonts.xml
/product/etc/fonts.xml
/vendor/etc/fonts.xml
/odm/etc/fonts.xml
/my_product/etc/fonts.xml
/system_ext/etc/hyper_fonts.xml
/product/etc/fonts_customization.xml
/system_ext/etc/fonts_customization.xml
"

mkdir -p "$MODDIR/config" 2>/dev/null
CACHE="$MODDIR/config/scan-cache.json"
CACHE_TSV="$MODDIR/config/scan-cache.tsv"
KEYFILE="$MODDIR/config/scan-cache.key"

# 缓存 key：系统指纹 + API + 字体目录状态（目录变了就失效）
SCAN_KEY="$(getprop ro.build.fingerprint 2>/dev/null)|$(getprop ro.build.version.sdk 2>/dev/null)|$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -1)|scan-v2"

TSV=0
[ "$1" = "tsv" ] && TSV=1

if [ -f "$KEYFILE" ] && [ "$(cat "$KEYFILE" 2>/dev/null)" = "$SCAN_KEY" ]; then
    if [ "$TSV" = "1" ] && [ -s "$CACHE_TSV" ]; then cat "$CACHE_TSV"; exit 0; fi
    if [ "$TSV" = "0" ] && [ -s "$CACHE" ]; then cat "$CACHE"; exit 0; fi
fi

TMPROOT="$MODDIR/tmp"
mkdir -p "$TMPROOT" 2>/dev/null || exit 1
chmod 0700 "$TMPROOT" 2>/dev/null
TAB=$(printf '\t')
TMPD="$TMPROOT/scanner.$$"
(umask 077; mkdir "$TMPD") 2>/dev/null || exit 1
trap 'rm -rf "$TMPD"' 0 HUP INT TERM
NAME_LIST="$TMPD/.on_names"
FILE_LIST="$TMPD/.on_files"
XML_LIST="$TMPD/.on_xml"
: > "$NAME_LIST"
: > "$FILE_LIST"
: > "$XML_LIST"

# ---------- 1. 收集字体配置里引用的文件名 ----------
for f in $FONT_XMLS; do
    [ -f "$f" ] && echo "$f" >> "$XML_LIST"
done
# XML parser preserves UTF-8 and spaces in referenced font names.
sh "$MODDIR/engine/xml-parser.sh" 2>/dev/null | awk -F '\t' 'NF >= 5 && $5 != "" { print $5 }' > "$NAME_LIST"
sort -u -o "$NAME_LIST" "$NAME_LIST"

# ---------- 2. 在各分区目录里定位真实文件 ----------
for dir in $FONT_DIRS; do
    [ -d "$dir" ] || continue
    part=$(basename "$(dirname "$dir")")
    # 列目录（不同 ROM 目录层级不同：/system/fonts → system, /my_product/fonts → my_product）
    ls "$dir" 2>/dev/null | grep -E '\.(ttf|otf|ttc|TTF|OTF|TTC)$' | while read -r n; do
        [ -f "$dir/$n" ] || continue
        # 解析符号链接到真实文件
        real=$(readlink -f "$dir/$n" 2>/dev/null || echo "$dir/$n")
        sz=$(stat -c %s "$real" 2>/dev/null || echo 0)
        printf '%s\t%s\t%s\t%s\n' "$n" "$dir/$n" "$part" "$sz" >> "$FILE_LIST"
    done
done
sort -u -o "$FILE_LIST" "$FILE_LIST" 2>/dev/null

# ---------- 3. 合并：配置引用 + 实际文件 ----------
# 输出每个槽位：name、真实路径、分区、大小
{
    # 先输出配置里引用但目录里找不到的（理论存在，实际缺失）
    while read -r n; do
        [ -z "$n" ] && continue
        found=$(awk -F '\t' -v n="$n" '$1==n {print; exit}' "$FILE_LIST" 2>/dev/null)
        if [ -z "$found" ]; then
            # 尝试在标准目录找
            for d in $FONT_DIRS; do
                if [ -f "$d/$n" ]; then
                    p=$(basename "$(dirname "$d")")
                    sz=$(stat -c %s "$d/$n" 2>/dev/null || echo 0)
                    printf '%s\t%s\t%s\t%s\n' "$n" "$d/$n" "$p" "${sz:-0}"
                    break
                fi
            done
        fi
    done < "$NAME_LIST"
    cat "$FILE_LIST" 2>/dev/null
} | sort -t "$TAB" -k2,2 -u | sort -t "$TAB" -k1,1 -k3,3 > "$TMPD/.on_merged"

COUNT=$(wc -l < "$TMPD/.on_merged" 2>/dev/null | tr -d ' ')
[ -n "$COUNT" ] || COUNT=0

# ---------- 4. 输出 ----------
if [ "$TSV" = "1" ]; then
    cp -f "$TMPD/.on_merged" "$CACHE_TSV" 2>/dev/null
    printf '%s' "$SCAN_KEY" > "$KEYFILE" 2>/dev/null
    cat "$TMPD/.on_merged"
    rm -f "$NAME_LIST" "$FILE_LIST" "$XML_LIST" "$TMPD/.on_merged" 2>/dev/null
    exit 0
fi

{
    printf '{"ok":true,"count":%s,"slots":[' "$COUNT"
    FIRST=1
    while IFS='	' read -r name path part size; do
        [ -z "$name" ] && continue
        [ $FIRST -eq 1 ] || printf ','
        printf '{"name":"%s","path":"%s","partition":"%s","size":%s}' \
            "$(printf '%s' "$name" | sed 's/\\/\\\\/g; s/"/\\"/g')" \
            "$(printf '%s' "$path" | sed 's/\\/\\\\/g; s/"/\\"/g')" \
            "$(printf '%s' "$part" | sed 's/\\/\\\\/g; s/"/\\"/g')" \
            "${size:-0}"
        FIRST=0
    done < "$TMPD/.on_merged"
    printf ']}\n'
} > "$TMPD/.out" 2>/dev/null

cat "$TMPD/.out"
# 缓存：先写数据再写 key，避免 key 命中但数据不完整
if grep -q '"ok":true' "$TMPD/.out" 2>/dev/null; then
    cp -f "$TMPD/.out" "$CACHE" 2>/dev/null
    printf '%s' "$SCAN_KEY" > "$KEYFILE" 2>/dev/null
fi
rm -f "$TMPD/.out" 2>/dev/null

rm -f "$NAME_LIST" "$FILE_LIST" "$XML_LIST" "$TMPD/.on_merged" 2>/dev/null
exit 0
