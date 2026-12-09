#!/system/bin/sh
# OmniFont - 槽位扫描（跨 ROM 通用）
#
# 槽位名从 fonts.xml 取，不从 /system/fonts 列目录 ——
# 我们的生成式挂载会把那里改写成自己的软链，列目录会越扫越乱。
#
# 性能：分级在 awk 内部完成（227 个名字无 fork），
# 文件大小一次 stat 批量取。

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
EXT_FILTER="$1"

mkdir -p "$MODDIR/config" 2>/dev/null
TMPD=$(mktemp -d 2>/dev/null || echo "$MODDIR/config")
NAMES_FILE="$TMPD/.on_$$"
SIZES_FILE="$TMPD/.os_$$"

# ---------- 1. 从字体配置取槽位名 ----------
FONT_XMLS=""
for f in \
    /system/etc/fonts.xml \
    /system_ext/etc/fonts.xml \
    /product/etc/fonts.xml \
    /system_ext/etc/hyper_fonts.xml \
    /product/etc/fonts_customization.xml \
    /system_ext/etc/fonts_customization.xml ; do
    [ -f "$f" ] && FONT_XMLS="$FONT_XMLS $f"
done

: > "$NAMES_FILE"
if [ -n "$FONT_XMLS" ]; then
    cat $FONT_XMLS 2>/dev/null \
        | tr -c 'A-Za-z0-9._+-' '\n' \
        | grep -E '\.(ttf|ttc|otf|TTF|TTC|OTF)$' \
        | sort -u > "$NAMES_FILE"
fi

# 配置取不到就退回目录列举
if [ ! -s "$NAMES_FILE" ]; then
    ls /system/fonts 2>/dev/null | grep -E '\.(ttf|ttc|otf|TTF|TTC|OTF)$' | sort -u > "$NAMES_FILE"
fi

# ---------- 2. 一次 stat 拿全部大小 ----------
: > "$SIZES_FILE"
if [ -d /system/fonts ]; then
    ( cd /system/fonts 2>/dev/null && stat -Lc '%s %n' *.ttf *.ttc *.otf 2>/dev/null ) > "$SIZES_FILE"
fi

# ---------- 3. awk 内部分级 ----------
ROM="$(getprop ro.product.model 2>/dev/null | sed 's/"/\\"/g')"
MGR="$(sh "$MODDIR/bin/env.sh" manager 2>/dev/null | tr -d '\n')"

awk -v EXT="$EXT_FILTER" -v ROM="$ROM" -v MGR="$MGR" \
    -v NAMES="$NAMES_FILE" -v SIZES="$SIZES_FILE" '
function classify(name, size,    l) {
    l = tolower(name)

    # 永不替换：emoji / 符号 / 图标
    if (l ~ /emoji|symbol|icon|material|fontawesome|dingbat|webdings/) return "skip"

    # DroidSans 是 Roboto 的兼容别名
    if (name ~ /^DroidSans(-Bold)?\.ttf$/) return "skip"

    # Noto 语言变体：CJK 保留，其余跳过
    if (name ~ /^NotoSansCJK|^NotoSerifCJK/) return "core"
    if (name ~ /^NotoSans[A-Z]|^NotoSerif[A-Z]/) return "skip"

    # MiSans 只留三个主字体
    if (name ~ /^MiSansVF\.ttf$|^MiSansLatinVF\.ttf$|^MiSansVF_Overlay\.ttf$/) return "core"
    if (name ~ /^MiSans/) return "skip"

    # 各语言 fallback
    if (l ~ /arabic|hebrew|thai|devanagari|tamil|telugu|kannada|malayalam|gujarati|gurmukhi|bengali|odia|myanmar|khmer|lao|tibetan|sinhala|ethiopic|georgian|armenian|naskh|kufi|nastaliq/) return "skip"
    if (l ~ /japanese|korean/) return "skip"

    # 装饰 / 品牌
    if (l ~ /bebas|coca|fzfw|chamberi|delagothic|gulfs|carrois|comingsoon|cutive|dancing|beihai|c800|lobster|noteworthy|chalk|marker|zcool|alibaba|huawei|honor|miui|logo|brand/) return "skip"

    # 衬线 / 等宽
    if (l ~ /serif|song|ming|mono|courier/) return "extra"

    # 核心文本字体
    if (l ~ /roboto|misans|notosans|droidsans|sourcehan|samsung|opposans|oplus|oneplussans|harmonyos|coloros|lanting|myriad|helvetica|inter|nunito/) return "core"

    if (size + 0 >= 1048576) return "core"
    return "other"
}

BEGIN {
    while ((getline line < SIZES) > 0) {
        n = split(line, a, " ")
        if (n >= 2) SZ[a[2]] = a[1]
    }
    close(SIZES)

    first = 1; count = 0; skip = 0
    printf "{\"ok\":true,\"rom\":\"%s\",\"manager\":\"%s\",\"slots\":[", ROM, MGR
}

{
    name = $0
    if (name == "") next

    if (EXT != "") {
        if (index(name, EXT) != length(name) - length(EXT) + 1) next
    }

    size = (name in SZ) ? SZ[name] : 0
    lv = classify(name, size)
    if (lv == "skip")  { skip++;  next }
    if (lv == "other") { next }

    printf "%s{\"name\":\"%s\",\"level\":\"%s\",\"size\":%s}", (first ? "" : ","), name, lv, size
    first = 0; count++
}

END {
    printf "],\"count\":%d,\"skipped\":%d}\n", count, skip
}
' "$NAMES_FILE"

rm -f "$NAMES_FILE" "$SIZES_FILE" 2>/dev/null
exit 0
