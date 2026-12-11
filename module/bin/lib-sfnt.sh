#!/system/bin/sh
# OmniFont - sfnt 解析库（被 omni.sh source）
# 支持 TTF / OTF / TTC 的表目录、name、OS/2、maxp、fvar 读取

# ---- 大端读取 ----
rd16() { xxd -s "$2" -l 2 -p "$1" 2>/dev/null | tr -d '\n'; }
rd32() { xxd -s "$2" -l 4 -p "$1" 2>/dev/null | tr -d '\n'; }
u16() { v=$(rd16 "$1" "$2"); [ -n "$v" ] && echo $((0x$v)) || echo 0; }
u32() { v=$(rd32 "$1" "$2"); [ -n "$v" ] && echo $((0x$v)) || echo 0; }

wr_u32() {
    v=$1; f=$2; p=$3
    a=$(( (v >> 24) & 255 )); b=$(( (v >> 16) & 255 ))
    c=$(( (v >> 8) & 255 ));  d=$(( v & 255 ))
    printf "$(printf '\\%03o\\%03o\\%03o\\%03o' $a $b $c $d)" | \
        dd of="$f" bs=1 seek="$p" conv=notrunc 2>/dev/null
}

wr_u16() {
    v=$1; f=$2; p=$3
    a=$(( (v >> 8) & 255 )); b=$(( v & 255 ))
    printf "$(printf '\\%03o\\%03o' $a $b)" | \
        dd of="$f" bs=1 seek="$p" conv=notrunc 2>/dev/null
}

# ---- 字体类型前缀 ----
sfnt_ver() { rd32 "$1" 0; }
is_ttc() { [ "$(dd if="$1" bs=1 count=4 2>/dev/null)" = "ttcf" ]; }

# ---- 表目录 ----
# 参数：文件、可选 sfnt 基址（默认 0）
num_tables() {
    base=${2:-0}
    u16 "$1" $((base + 4))
}

# 找表，输出 "offset length"
find_table() {
    f=$1; want=$2; base=${3:-0}
    size=$(stat -Lc %s "$f" 2>/dev/null) || return 1
    [ "$base" -ge 0 ] && [ "$base" -le "$((size - 12))" ] || return 1
    case "$(rd32 "$f" "$base")" in 00010000|4f54544f|74727565) ;; *) return 1 ;; esac
    n=$(num_tables "$f" "$base")
    [ "$n" -ge 1 ] && [ "$n" -le 100 ] && [ "$((n * 16))" -le "$((size - base - 12))" ] || return 1
    i=0
    while [ "$i" -lt "$n" ]; do
        rec=$((base + 12 + i * 16))
        tag=$(dd if="$f" bs=1 skip="$rec" count=4 2>/dev/null)
        if [ "$tag" = "$want" ]; then
            off=$(u32 "$f" $((rec + 8)))
            len=$(u32 "$f" $((rec + 12)))
            [ "$off" -ge 0 ] && [ "$off" -le "$size" ] && [ "$len" -ge 0 ] && [ "$len" -le "$((size - off))" ] || return 1
            echo "$off $len"
            return 0
        fi
        i=$((i + 1))
    done
    return 1
}

# ---- name 表 ----
# 用法: name_field <文件> <nameID> [sfntBase]
name_field() {
    f=$1; nid=$2; base=${3:-0}
    r=$(find_table "$f" "name" "$base") || return 1
    set -- $r
    noff=$1; nlen=$2
    # sfnt 表目录里的 offset 在 TTC 与独立 TTF 中都是绝对偏移，直接用
    start=$noff

    [ "$nlen" -ge 6 ] || return 1
    cnt=$(u16 "$f" $((start + 2)))
    stroff=$(u16 "$f" $((start + 4)))
    [ "$((6 + cnt * 12))" -le "$stroff" ] && [ "$stroff" -le "$nlen" ] || return 1

    # 优先 Windows(3)+Unicode(1) 或 Unicode(0)
    for prio in "3 1" "3 0" "0 3" "3 10"; do
        p=$(echo "$prio" | cut -d' ' -f1)
        e=$(echo "$prio" | cut -d' ' -f2)
        i=0
        while [ "$i" -lt "$cnt" ]; do
            rec=$((start + 6 + i * 12))
            pid=$(u16 "$f" $rec)
            eid=$(u16 "$f" $((rec + 2)))
            nid2=$(u16 "$f" $((rec + 6)))
            slen=$(u16 "$f" $((rec + 8)))
            soff=$(u16 "$f" $((rec + 10)))
            if [ "$pid" = "$p" ] && [ "$eid" = "$e" ] && [ "$nid2" = "$nid" ] && [ "$slen" -gt 0 ] &&
               [ "$((stroff + soff + slen))" -le "$nlen" ] && [ "$((slen % 2))" -eq 0 ]; then
                abs=$((start + stroff + soff))
                str=$(dd if="$f" bs=1 skip="$abs" count="$slen" 2>/dev/null | \
                      iconv -f UTF-16BE -t UTF-8 2>/dev/null | tr -d '\000')
                [ -n "$str" ] && { echo "$str"; return 0; }
            fi
            i=$((i + 1))
        done
    done
    return 1
}

# ---- 各字段 ----
font_weight() {
    f=$1; base=${2:-0}
    r=$(find_table "$f" "OS/2" "$base") || { echo ""; return 1; }
    set -- $r
    [ "$2" -ge 6 ] || return 1
    u16 "$f" $(( $1 + 4 ))
}

font_weight_offset() {
    f=$1; base=${2:-0}
    r=$(find_table "$f" "OS/2" "$base") || return 1
    set -- $r
    [ "$2" -ge 6 ] || return 1
    echo $(( $1 + 4 ))
}

glyph_count() {
    f=$1; base=${2:-0}
    r=$(find_table "$f" "maxp" "$base") || { echo ""; return 1; }
    set -- $r
    [ "$2" -ge 6 ] || return 1
    u16 "$f" $(( $1 + 4 ))
}

is_variable() {
    f=$1; base=${2:-0}
    find_table "$f" "fvar" "$base" >/dev/null 2>&1 && echo 1 || echo 0
}

table_tags() {
    f=$1; base=${2:-0}
    n=$(num_tables "$f" "$base")
    i=0; out=""
    while [ "$i" -lt "$n" ]; do
        rec=$((base + 12 + i * 16))
        tag=$(dd if="$f" bs=1 skip="$rec" count=4 2>/dev/null)
        out="$out$tag "
        i=$((i + 1))
    done
    echo "$out"
}

# ---- 可变字体轴（fvar）----
# 输出: "wght:100-900(400) wdth:75-100(100) "
# Decode using signed high and unsigned low words; never require uint32
# arithmetic on a shell with a 32-bit signed integer type.
sfnt_fixed16_raw() {
    hi=$(u16 "$1" "$2")
    lo=$(u16 "$1" "$(( $2 + 2 ))")
    [ "$hi" -lt 32768 ] || hi=$((hi - 65536))
    echo $((hi * 65536 + lo))
}

fvar_axes() (
    f=$1; base=${2:-0}
    r=$(find_table "$f" "fvar" "$base") || return 1
    set -- $r
    off=$1; len=$2
    [ "$len" -ge 16 ] && [ "$(rd32 "$f" "$off")" = 00010000 ] || return 1
    axesOff=$(u16 "$f" $((off + 4)))
    axisCount=$(u16 "$f" $((off + 8)))
    axisSize=$(u16 "$f" $((off + 10)))
    [ "$axisCount" -ge 1 ] && [ "$axesOff" -ge 16 ] && [ "$axesOff" -le "$len" ] &&
        [ "$axisSize" -eq 20 ] && [ "$axisCount" -le 64 ] &&
        [ "$axisCount" -le "$(((len - axesOff) / axisSize))" ] || return 1

    i=0; out=""; seen=""
    while [ "$i" -lt "$axisCount" ]; do
        r2=$((off + axesOff + i * axisSize))
        tag=$(dd if="$f" bs=1 skip="$r2" count=4 2>/dev/null)
        case "$tag" in ???? ) ;; *) return 1 ;; esac
        case "$tag" in *[!A-Za-z0-9]*) return 1 ;; esac
        case " $seen " in *" $tag "*) return 1 ;; esac
        seen="$seen $tag"
        mn=$(sfnt_fixed16_raw "$f" $((r2 + 4)))
        df=$(sfnt_fixed16_raw "$f" $((r2 + 8)))
        mx=$(sfnt_fixed16_raw "$f" $((r2 + 12)))
        [ "$mn" -le "$df" ] && [ "$df" -le "$mx" ] || return 1
        values=$(LC_ALL=C awk -v mn="$mn" -v df="$df" -v mx="$mx" 'BEGIN {printf "%.17g-%.17g(%.17g)", mn/65536, mx/65536, df/65536}')
        out="$out$tag:$values "
        i=$((i + 1))
    done
    printf '%s\n' "$out"
)

# 字重能力：static | variable | family
weight_capability() {
    f=$1; base=${2:-0}
    if find_table "$f" "fvar" "$base" >/dev/null 2>&1; then
        ax=$(fvar_axes "$f" "$base" 2>/dev/null)
        case "$ax" in
            *wght:*) echo "variable" ;;
            *) echo "variable-no-wght" ;;
        esac
    else
        echo "static"
    fi
}
