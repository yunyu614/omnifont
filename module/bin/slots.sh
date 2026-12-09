#!/system/bin/sh
# OmniFont - 槽位扫描（跨 ROM 通用）
#
# 不绑定任何厂商：# 从系统字体清单里取「本机实际在用的字体」，
# 按安全等级分三类，避免换字体把 emoji、图标、多语言 fallback 弄坏。
#
# 用法: sh bin/slots.sh [扩展名过滤，如 .ttf]

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)

esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

# ---------- 1. 找本机的字体清单 ----------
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

# 收集清单里引用的字体名（二进制 XML 用 strings 提取）
NAMES=""
for x in $FONT_XMLS; do
    NAMES="$NAMES
$(strings "$x" 2>/dev/null | grep -oE "[A-Za-z0-9_.-]+\.(ttf|ttc|otf|TTF|TTC|OTF)")"
done

if [ -z "$(printf '%s' "$NAMES" | tr -d ' \n')" ]; then
    # 清单取不到时退化为目录扫描
    NAMES=$(ls /system/fonts 2>/dev/null)
fi

NAMES=$(printf '%s\n' "$NAMES" | sed 's/[[:space:]]*$//' | grep -v '^$' | sort -u)

# ---------- 2. 分级规则 ----------
classify() {
    n="$1"

    # 扩展名过滤（TTF 不能挂 TTC 槽位）
    case "$EXT" in
        "") ;;
        *) case "$n" in *"$EXT") ;; *) echo other; return ;; esac ;;
    esac

    lower=$(printf '%s' "$n" | tr 'A-Z' 'a-z')

    # ---- 永不替换：emoji / 符号 / 图标 ----
    case "$lower" in
        *emoji*|*symbol*|*icon*|*material*|*fontawesome*|*dingbat*|*webdings*)
            echo skip; return ;;
    esac

    # ---- 永不替换：各语言专属 fallback（换成中文字体会让该语言变方块）----
    case "$lower" in
        *arabic*|*hebrew*|*thai*|*devanagari*|*tamil*|*telugu*|*kannada*|*malayalam*|\
        *gujarati*|*gurmukhi*|*bengali*|*odia*|*myanmar*|*khmer*|*lao*|*tibetan*|\
        *sinhala*|*ethiopic*|*georgian*|*armenian*|*naskh*|*kufi*|*nastaliq*|\
        *japanese*|*korean*|*sc*|*tc*|*hk*|*jp*|*kr*)
            echo skip; return ;;
    esac

    # ---- 永不替换：装饰 / 品牌 / 趣味字体 ----
    case "$lower" in
        *bebas*|*coca*|*fzfw*|*chamberi*|*delagothic*|*gulfs*|*carrois*|*comingsoon*|\
        *cutive*|*dancing*|*beihai*|*c800*|*lobster*|*noteworthy*|*chalk*|*marker*|\
        *zcool*|*alibaba*|*huawei*|*honor*|*miui*|*logo*|*brand*)
            echo skip; return ;;
    esac

    # ---- Noto 小语种变体：NotoSansXxx / NotoSerifXxx（Xxx 大写开头）----
    # CJK 是主字体要保留；其余（Adlam/Ahom/Balinese…）是语言 fallback，换了会坏
    case "$n" in
        NotoSansCJK*|NotoSerifCJK*) echo core; return ;;
        NotoSans[A-Z]*|NotoSerif[A-Z]*) echo skip; return ;;
    esac

    # MiSansL3 是层级字重变体，不随正文走，保守跳过
    case "$n" in
        MiSansL3*) echo skip; return ;;
    esac

    # ---- 可选：衬线 / 等宽 ----
    case "$lower" in
        *serif*|*song*|*ming*|*mono*|*courier*)
            echo extra; return ;;
    esac

    # ---- 核心：系统主文本字体 ----
    case "$lower" in
        *roboto*|*misans*|*notosans*|*droidsans*|*sourcehan*|*samsungone*|*samsung*|\
        *opposans*|*oplus*|*oneplussans*|*harmonyos*|*coloros*|*lanting*|*myriad*|\
        *helvetica*|*inter*|*nunito*)
            echo core; return ;;
    esac

    # ---- 兜底：fonts.xml 里引用且体积够大，视为文本字体 ----
    p="/system/fonts/$n"
    if [ -e "$p" ]; then
        sz=$(stat -Lc %s "$p" 2>/dev/null || echo 0)
        if [ "$sz" -ge 1048576 ] 2>/dev/null; then
            echo core
            return
        fi
    fi

    echo other
}

# ---------- 3. 输出 ----------
EXT="$1"

printf '{"ok":true,"rom":%s,"manager":%s,"metamodule":%s,"fontXmls":%s,"slots":[' \
    "\"$(sh "$MODDIR/bin/env.sh" rom 2>/dev/null | sed 's/"/\\"/g')\"" \
    "\"$(sh "$MODDIR/bin/env.sh" manager 2>/dev/null | tr -d '\n')\"" \
    "$(sh "$MODDIR/bin/env.sh" metamodule 2>/dev/null | tr -d '\n')" \
    "\"$(printf '%s' "$FONT_XMLS" | tr -s ' ' | sed 's/^ //')\""

FIRST=1
printf '%s\n' "$NAMES" | while IFS= read -r n; do
    [ -z "$n" ] && continue
    p="/system/fonts/$n"
    [ -e "$p" ] || continue

    lv=$(classify "$n")
    case "$lv" in
        core|extra) ;;
        skip)  echo x >> /tmp/.omni_skip.$$ ; continue ;;
        *)     continue ;;
    esac

    link=0
    [ -L "$p" ] && link=1
    sz=$(stat -Lc %s "$p" 2>/dev/null || echo 0)

    if [ $FIRST -eq 1 ]; then FIRST=0; else printf ','; fi
    printf '{"name":"%s","level":"%s","symlink":%s,"size":%s}' \
        "$(esc "$n")" "$lv" "$link" "$sz"
done > /tmp/.omni_slots.$$ 2>/dev/null

# 拼接（子 shell 里 FIRST 不可见，统一在这里收尾）
SLOTS=$(cat /tmp/.omni_slots.$$ 2>/dev/null | sed 's/^,//')
rm -f /tmp/.omni_slots.$$ 2>/dev/null

SKIPN=$(wc -l < /tmp/.omni_skip.$$ 2>/dev/null | tr -d ' ')
rm -f /tmp/.omni_skip.$$ 2>/dev/null
[ -n "$SKIPN" ] || SKIPN=0

printf '%s],"skipped":%s}\n' "$SLOTS" "$SKIPN"
exit 0
