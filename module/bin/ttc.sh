#!/system/bin/sh
# OmniFont - TTC 拆包 / 打包
# 用法: sh bin/ttc.sh split <name.ttc>
#       sh bin/ttc.sh pack "a.ttf,b.ttf,c.ttf"
#
# 性能要点：表数据用 tail|head 流式追加，避免 dd bs=1 逐字节搬运

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
. "$MODDIR/bin/paths.sh" 2>/dev/null
FONTS=${OF_TTC_FONTS_DIR:-$FONTS}
OUTDIR=${OF_TTC_OUT_DIR:-$TOOLSOUT}
. "$MODDIR/bin/lib-sfnt.sh"

esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
jstr() { printf '"%s"' "$(esc "$1")"; }

align4() { echo $(( ($1 + 3) & ~3 )); }

mkdir -p "$OUTDIR" 2>/dev/null

# 复制 src 的 [off, off+len) 到 dst 末尾（流式，快）
append_range() {
    tail -c +$(( $2 + 1 )) "$1" 2>/dev/null | head -c "$3" >> "$4"
}

# 提取 TTC 中第 idx 个字体到 out（供 .ttf 槽位使用 TTC 字体时自动转换）
extract_one() {
    SRC="$1"; IDX="$2"; OUT="$3"
    NFD=$(u32 "$SRC" 8)
    [ "$IDX" -lt "$NFD" ] 2>/dev/null || return 1
    SFNT=$(u32 "$SRC" $((12 + IDX * 4)))
    NT=$(u16 "$SRC" $((SFNT + 4)))
    [ "$NT" -gt 0 ] 2>/dev/null || return 1

    rm -f "$OUT"
    dd if="$SRC" bs=1 skip="$SFNT" count=12 of="$OUT" 2>/dev/null
    dd if=/dev/zero bs=1 count=$((NT * 16)) >> "$OUT" 2>/dev/null

    POS=$((12 + NT * 16))
    I=0
    while [ "$I" -lt "$NT" ]; do
        R=$((SFNT + 12 + I * 16))
        CKS=$(u32 "$SRC" $((R + 4)))
        TOFF=$(u32 "$SRC" $((R + 8)))
        TLEN=$(u32 "$SRC" $((R + 12)))
        DREC=$((12 + I * 16))
        dd if="$SRC" bs=1 skip="$R" count=4 of="$OUT" bs=1 seek="$DREC" conv=notrunc 2>/dev/null
        wr_u32 "$CKS" "$OUT" $((DREC + 4))
        wr_u32 "$POS" "$OUT" $((DREC + 8))
        wr_u32 "$TLEN" "$OUT" $((DREC + 12))
        append_range "$SRC" "$TOFF" "$TLEN" "$OUT"
        PAD=$(( $(align4 "$TLEN") - TLEN ))
        [ "$PAD" -gt 0 ] && dd if=/dev/zero bs=1 count="$PAD" >> "$OUT" 2>/dev/null
        POS=$((POS + $(align4 "$TLEN")))
        I=$((I + 1))
    done
    [ -s "$OUT" ]
}

# ============ 拆包 ============
do_split() {
    N="$1"
    SRC="$FONTS/$N"
    [ -f "$SRC" ] || { echo '{"ok":false,"error":"文件不存在"}'; exit 1; }
    is_ttc "$SRC" || { echo '{"ok":false,"error":"不是 TTC 文件"}'; exit 1; }

    NFD=$(u32 "$SRC" 8)
    [ "$NFD" -gt 0 ] 2>/dev/null || { echo '{"ok":false,"error":"TTC 头损坏"}'; exit 1; }
    [ "$NFD" -le 64 ] || { echo '{"ok":false,"error":"字体数量异常"}'; exit 1; }

    BASE=$(basename "$N")
    BASE=$(printf '%s' "$BASE" | sed 's/\.[tT][tT][cC]$//')

    ITEMS=""
    IDX=0

    while [ "$IDX" -lt "$NFD" ]; do
        SFNT=$(u32 "$SRC" $((12 + IDX * 4)))
        NT=$(u16 "$SRC" $((SFNT + 4)))
        [ "$NT" -gt 0 ] 2>/dev/null && [ "$NT" -lt 200 ] || { IDX=$((IDX+1)); continue; }

        OUT="$OUTDIR/${BASE}_$IDX.ttf"
        rm -f "$OUT"

        # 1. header + 目录占位
        dd if="$SRC" bs=1 skip="$SFNT" count=12 of="$OUT" 2>/dev/null
        dd if=/dev/zero bs=1 count=$((NT * 16)) >> "$OUT" 2>/dev/null

        # 2. 逐表追加数据
        POS=$((12 + NT * 16))
        I=0
        while [ "$I" -lt "$NT" ]; do
            R=$((SFNT + 12 + I * 16))
            CKS=$(u32 "$SRC" $((R + 4)))
            TOFF=$(u32 "$SRC" $((R + 8)))
            TLEN=$(u32 "$SRC" $((R + 12)))

            # 目录项
            DREC=$((12 + I * 16))
            dd if="$SRC" bs=1 skip="$R" count=4 of="$OUT" bs=1 seek="$DREC" conv=notrunc 2>/dev/null
            wr_u32 "$CKS" "$OUT" $((DREC + 4))
            wr_u32 "$POS" "$OUT" $((DREC + 8))
            wr_u32 "$TLEN" "$OUT" $((DREC + 12))

            # 表数据（流式）
            append_range "$SRC" "$TOFF" "$TLEN" "$OUT"

            PAD=$(( $(align4 "$TLEN") - TLEN ))
            [ "$PAD" -gt 0 ] && dd if=/dev/zero bs=1 count="$PAD" >> "$OUT" 2>/dev/null

            POS=$((POS + $(align4 "$TLEN")))
            I=$((I + 1))
        done

        FAM=$(name_field "$OUT" 1 0 2>/dev/null)
        [ -z "$FAM" ] && FAM="字体 $IDX"
        ITEMS="$ITEMS${ITEMS:+,}$(printf '{"file":%s,"family":%s,"size":%s}' \
            "$(jstr "$(basename "$OUT")")" "$(jstr "$FAM")" "$(stat -c %s "$OUT" 2>/dev/null || echo 0)")"

        IDX=$((IDX + 1))
    done

    printf '{"ok":true,"count":%s,"dir":%s,"items":[%s],"text":%s}\n' \
        "$NFD" "$(jstr "$OUTDIR")" "$ITEMS" \
        "$(jstr "已拆出 $NFD 个字体 → $OUTDIR
用「导入字体」或文件管理器把它们加入字体库")"
}

# ============ 打包 ============
do_pack() {
    NAMES="$1"
    [ -n "$NAMES" ] || { echo '{"ok":false,"error":"没有选择字体"}'; exit 1; }

    LIST=""
    CNT=0
    OLDIFS=$IFS; IFS=','
    for n in $NAMES; do
        [ -f "$FONTS/$n" ] || { IFS=$OLDIFS; printf '{"ok":false,"error":%s}\n' "$(jstr "缺少 $n")"; exit 1; }
        LIST="$LIST$n
"
        CNT=$((CNT + 1))
    done
    IFS=$OLDIFS

    [ "$CNT" -ge 2 ] || { echo '{"ok":false,"error":"至少需要 2 个字体"}'; exit 1; }

    OUT="$OUTDIR/merged_$(date +%s).ttc"
    rm -f "$OUT"

    # 1. 头 + offset 表占位
    printf 'ttcf' > "$OUT"
    wr_u32 65536 "$OUT" 4
    wr_u32 "$CNT" "$OUT" 8
    dd if=/dev/zero bs=1 count=$((CNT * 4)) >> "$OUT" 2>/dev/null

    # 2. 逐个追加
    POS=$((12 + CNT * 4))
    I=0
    while IFS= read -r n; do
        [ -z "$n" ] && continue
        F="$FONTS/$n"
        SZ=$(stat -c %s "$F" 2>/dev/null || echo 0)

        wr_u32 "$POS" "$OUT" $((12 + I * 4))

        # 整文件追加（cat 最快）
        cat "$F" >> "$OUT" 2>/dev/null

        # 修正表目录 offset 为 TTC 内绝对偏移
        NT=$(u16 "$F" 4)
        J=0
        while [ "$J" -lt "$NT" ]; do
            R=$((12 + J * 16))
            OLDOFF=$(u32 "$F" $((R + 8)))
            wr_u32 $((OLDOFF + POS)) "$OUT" $((POS + R + 8))
            J=$((J + 1))
        done

        PAD=$(( $(align4 "$SZ") - SZ ))
        [ "$PAD" -gt 0 ] && dd if=/dev/zero bs=1 count="$PAD" >> "$OUT" 2>/dev/null

        POS=$((POS + $(align4 "$SZ")))
        I=$((I + 1))
    done <<EOF
$LIST
EOF

    BN=$(basename "$OUT")
    SZ=$(stat -c %s "$OUT" 2>/dev/null || echo 0)
    printf '{"ok":true,"file":%s,"size":%s,"count":%s,"text":%s}\n' \
        "$(jstr "$BN")" "$SZ" "$CNT" \
        "$(jstr "已打包 $CNT 个字体 → $BN ($((SZ / 1024)) KB)
用「导入字体」把它加入字体库")"
}

case "$1" in
    first)
        extract_one "$2" "${3:-0}" "$4" && echo '{"ok":true}' || echo '{"ok":false}'
        ;;
    split) do_split "$2" ;;
    pack)  do_pack "$2" ;;
    *) echo '{"ok":false,"error":"用法: ttc.sh split|pack"}' ;;
esac
