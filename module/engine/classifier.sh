#!/system/bin/sh
# OmniFont - 字体槽位分类
#
# 输入：scanner.sh 的 slots（JSON 里取 name/partition/size），
#       以及在 xml-parser.sh 里出现的 family/lang 关系。
#
# 输出：每个槽位的 role 与 risk。
#   role: core-cjk | core-latin | emoji | mono | serif | symbol | icon | clock | display | fallback | unknown
#   risk: safe | low | medium | high | protected
#
# 判定原则（任务书要求）：
#   - 不能只看文件名含 CJK/SC/JP 就认定用途
#   - 不能只看体积判断中英文
#   - 结合 XML 里的 family/lang 引用 + standby 目录位置

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}

TMPROOT="$MODDIR/tmp"
mkdir -p "$TMPROOT" 2>/dev/null || exit 1
chmod 0700 "$TMPROOT" 2>/dev/null
TAB=$(printf '\t')
TMPD="$TMPROOT/classifier.$$"
(umask 077; mkdir "$TMPD") 2>/dev/null || exit 1
trap 'rm -rf "$TMPD"' 0 HUP INT TERM

# tsv 模式加缓存：planner 每次都调，全量 classify 要 20s+
TSV_REQ=0
[ "$1" = "tsv" ] && TSV_REQ=1
CCACHE="$MODDIR/config/class-cache.tsv"
CKEYFILE="$MODDIR/config/class-cache.key"
SLOT_PATHS=$(sh "$MODDIR/engine/scanner.sh" tsv 2>/dev/null)
CKEY="$(cat "$MODDIR/config/scan-cache.key" 2>/dev/null)|$(cat "$MODDIR/config/current" "$MODDIR/config/cjk" "$MODDIR/config/latin" 2>/dev/null | md5sum 2>/dev/null | cut -d' ' -f1)"

if [ "$TSV_REQ" = "1" ] && [ -f "$CCACHE" ] && [ -f "$CKEYFILE" ] && \
   [ "$(cat "$CKEYFILE" 2>/dev/null)" = "$CKEY" ]; then
    cat "$CCACHE"
    wc -l < "$CCACHE" | tr -d ' ' > "$MODDIR/config/slot-total"
    exit 0
fi

# 0) name → 真实路径（兜底分类用）
# 1) 槽位原始信息直接由本轮 TSV 扫描结果生成，避免再次扫描和 JSON 正则解析。
printf '%s\n' "$SLOT_PATHS" | awk -F '\t' 'NF >= 4 { print $1 "\t" $3 "\t" $4 }' > "$TMPD/.slots"

# 2) XML 引用关系：file <TAB> family <TAB> lang
sh "$MODDIR/engine/xml-parser.sh" 2>/dev/null > "$TMPD/.xml"
awk -F'\t' '!seen[$5]++ { print $5"\t"$1"\t"$2 }' "$TMPD/.xml" > "$TMPD/.ref"
# 主 family（sans-serif / DEFAULT）
awk -F'\t' '$2=="sans-serif" || $2=="" { print $1 }' "$TMPD/.ref" | sort -u > "$TMPD/.core_files"
CORE_LIST=$(tr '\n' ' ' < "$TMPD/.core_files" 2>/dev/null)

# 将 XML 引用和真实路径一次性关联，避免每个槽位反复启动 awk。
printf '%s\n' "$SLOT_PATHS" | awk -F'\t' 'NF >= 2 { print $1"\t"$2 }' > "$TMPD/.paths"
awk -F'\t' '
    FILENAME == ARGV[1] { if (!($1 in fam)) { fam[$1]=$2; lang[$1]=$3 } ; next }
    FILENAME == ARGV[2] { if (!($1 in path)) path[$1]=$2; next }
    FILENAME == ARGV[3] {
        printf "%s\t%s\t%s\t%s\t%s\t%s\n", $1, $2, $3,
            fam[$1], lang[$1], path[$1]
    }
' "$TMPD/.ref" "$TMPD/.paths" "$TMPD/.slots" > "$TMPD/.enriched"

TSV=0
[ "$1" = "tsv" ] && TSV=1

[ "$TSV" = "0" ] && printf '{"ok":true,"slots":['
FIRST=1
while IFS='	' read -r name part size; do
    [ -z "$name" ] && continue
    lname=$(printf '%s' "$name" | tr 'A-Z' 'a-z')

    fam=""; lang=""
    [ -f "$TMPD/.ref" ] && { fam=$(awk -F'\t' -v n="$name" '$1==n{print $2; exit}' "$TMPD/.ref"); lang=$(awk -F'\t' -v n="$name" '$1==n{print $3; exit}' "$TMPD/.ref"); }

    role="unknown"; risk="medium"

    # ---- 保护类（永不自动替换）----
    case "$lname" in
        *emoji*)                 role="emoji";  risk="protected" ;;
        *symbol*|*material*)     role="symbol"; risk="protected" ;;
        *icon*|*fontawesome*|*webdings*|*dingbat*) role="icon"; risk="protected" ;;
        *clock*|*lockscreen*)    role="clock";  risk="protected" ;;
    esac

    # 系统主字体入口（含全字符，不能被单语言字体顶替）
    if [ "$role" = "unknown" ]; then
        # 收窄：只认明确的系统主字体入口，避免 *overlay* 误伤普通字体
        case "$lname" in
            *misansvf_overlay.ttf|*_overlay.ttf|*misansvf.ttf) role="core-main"; risk="safe" ;;
        esac
    fi

    if [ "$role" = "unknown" ]; then
        # 注意：*serif* 会误中 sans-serif，必须先排除 sans
        case "$fam" in
            mono*|*monospace*) role="mono";  risk="low" ;;
            sans-*) ;;
            serif|*serif-*|*_serif*|*serif_*) role="serif"; risk="low" ;;
        esac
    fi

    if [ "$role" = "unknown" ]; then
        # SC/TC/HK 必须作为独立词标记（-SC. / _SC. / 结尾），
        # 否则 CarroisGothicSC 会被误判成中文
        case "$lname" in
            *cjk*|*-sc.*|*_sc.*|*-tc.*|*_tc.*|*-hk.*|*chinese*|*han-sans*|*han-serif*) role="core-cjk"; risk="safe" ;;
            *latin*|*roboto*|*helvetica*|*inter-*|*nunito*|*myriad*) role="core-latin"; risk="safe" ;;
        esac
    fi

    # XML 的 lang 属性是更硬的证据
    case "$lang" in
        zh*|*-Hans*|*-Hant*) role="core-cjk";   risk="safe" ;;
        ja*|ko*)             role="fallback";   risk="medium" ;;
        "") ;;
        # 非中英语言（藏文/阿拉伯文/希伯来文/泰文…）不占核心槽位：
        # 它们在 fonts.xml 里是 fallback 链的一部分，替换核心槽位没有意义，
        # 反而会让这些字符的渲染落到错误的字体上。
        *)                   [ "$role" = "unknown" ] && { role="fallback"; risk="medium"; } ;;
    esac

    # 主 family 引用的文件 → 正文主字体
    case " $CORE_LIST " in *" $name "*) _iscore=1 ;; *) _iscore=0 ;; esac
    if [ "$_iscore" = "1" ]; then
        case "$role" in
            unknown|fallback) role="core-latin"; risk="safe" ;;
        esac
    fi

    # 兜底：不再用文件大小判断（缺陷 6）
    # 改为读字体内部信息：字形数量级 + name 表族名。
    # 仅对未分类且有真实文件的槽位执行，避免 230 个槽位全量解析。
    if [ "$role" = "unknown" ]; then
        # 只对体积够大的再解析，小文件必然是 fallback（省掉 200+ 次 xxd）
        case "$size" in ''|*[!0-9]*) size=0 ;; esac
        if [ "$size" -lt 524288 ] 2>/dev/null; then
            role="fallback"; risk="medium"
            cov=""
        else
            cov=""
            # 用真实 cmap 覆盖率判定（lang.sh 有缓存），不再用字形数阈值：
            # 藏文/阿拉伯文字体字形数常在 500~8000 之间，会被旧的 latin 阈值误判。
            if [ -n "$path" ] && [ -f "$path" ]; then
                cov=$(sh "$MODDIR/engine/lang.sh" "$path" 2>/dev/null)
            fi
        fi
        if [ "$role" = "unknown" ]; then
            case "$cov" in
                cjk)   role="core-cjk";   risk="medium" ;;
                latin) role="core-latin"; risk="medium" ;;
                both)  role="core-latin"; risk="medium" ;;
                *)     role="fallback";   risk="medium" ;;
            esac
        fi
    fi

    if [ "$TSV" = "1" ]; then
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$part" "${size:-0}" "$role" "$risk" "$fam" "$lang" >> "$TMPD/.tsvout"
    else
    [ $FIRST -eq 1 ] || printf ','
    printf '{"name":"%s","partition":"%s","size":%s,"role":"%s","risk":"%s","family":"%s","lang":"%s"}' \
        "$(printf '%s' "$name" | sed 's/"/\\"/g')" \
        "$(printf '%s' "$part" | sed 's/"/\\"/g')" \
        "${size:-0}" "$role" "$risk" \
        "$(printf '%s' "$fam" | sed 's/"/\\"/g')" \
        "$(printf '%s' "$lang" | sed 's/"/\\"/g')"
    fi
    FIRST=0
done < "$TMPD/.enriched"
[ "$TSV" = "0" ] && printf ']}\n'

# tsv 模式：把累积结果输出并落盘缓存
if [ "$TSV" = "1" ]; then
    [ -s "$TMPD/.tsvout" ] && cat "$TMPD/.tsvout"
fi
if [ "$TSV" = "1" ] && [ -s "$TMPD/.tsvout" ]; then
    cp -f "$TMPD/.tsvout" "$CCACHE" 2>/dev/null
    wc -l < "$TMPD/.tsvout" | tr -d ' ' > "$MODDIR/config/slot-total"
    printf '%s' "$CKEY" > "$CKEYFILE" 2>/dev/null
fi

rm -rf "$TMPD" 2>/dev/null
exit 0
