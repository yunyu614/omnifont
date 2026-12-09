#!/system/bin/sh
# OmniFont - 字体瘦身（表级精简）
#
# 说明：本工具做的是「表级裁剪」——移除对渲染无用的表，
# 不重排字形。真正的子集化（按字符集删字形）需要 fonttools/pyftsubset，
# 模块内不依赖 Python，故不做。
#
# 用法: sh bin/slim.sh <字体文件> [safe|aggressive]

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
. "$MODDIR/bin/paths.sh" 2>/dev/null
FONTS="$FONTS"
OUTDIR="$TOOLSOUT"
. "$MODDIR/bin/lib-sfnt.sh"

esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
jstr() { printf '"%s"' "$(esc "$1")"; }
align4() { echo $(( ($1 + 3) & ~3 )); }

mkdir -p "$OUTDIR" 2>/dev/null

# 安全模式：无渲染影响的表
is_droppable_safe() {
    case "$1" in
        DSIG|hdmx|LDMX|LTSH|VDMX|gasp|meta|PCLT|EBSC|bdat|bloc) return 0 ;;
    esac
    return 1
}

# 激进模式：再删 hinting（文字会略粗糙）
is_droppable_hard() {
    case "$1" in
        fpgm|prep|cvt\ |cvt) return 0 ;;
    esac
    return 1
}

N="$1"
MODE="${2:-safe}"
SRC="$FONTS/$N"
[ -f "$SRC" ] || SRC="$N"
[ -f "$SRC" ] || { echo '{"ok":false,"error":"文件不存在"}'; exit 1; }

NT=$(num_tables "$SRC" 0)
[ "$NT" -gt 0 ] 2>/dev/null || { echo '{"ok":false,"error":"字体表目录损坏"}'; exit 1; }

ORIG=$(stat -c %s "$SRC" 2>/dev/null || echo 0)
BN=$(basename "$SRC")
BASE=$(printf '%s' "$BN" | sed 's/\.[a-zA-Z]*$//')
OUT="$OUTDIR/${BASE}-slim.ttf"
rm -f "$OUT"

# ---------- 1. 统计要保留的表 ----------
KEEP=""
KEEPN=0
DROPPED=""
I=0
while [ "$I" -lt "$NT" ]; do
    R=$((12 + I * 16))
    tag=$(dd if="$SRC" bs=1 skip="$R" count=4 2>/dev/null)
    drop=0
    is_droppable_safe "$tag" && drop=1
    [ "$MODE" = "aggressive" ] && is_droppable_hard "$(printf '%s' "$tag" | tr -d '\n')" && drop=1

    if [ "$drop" = "1" ]; then
        DROPPED="$DROPPED$tag "
    else
        KEEP="$KEEP$I
"
        KEEPN=$((KEEPN + 1))
    fi
    I=$((I + 1))
done

[ "$KEEPN" -gt 0 ] || { echo '{"ok":false,"error":"没有可保留的表"}'; exit 1; }

# ---------- 2. 重建 ----------
# header
dd if="$SRC" bs=1 count=12 of="$OUT" 2>/dev/null
wr_u16 "$KEEPN" "$OUT" 4

# 目录占位
dd if=/dev/zero bs=1 count=$((KEEPN * 16)) >> "$OUT" 2>/dev/null

POS=$((12 + KEEPN * 16))
OUTI=0
while IFS= read -r idx; do
    [ -z "$idx" ] && continue
    R=$((12 + idx * 16))
    CKS=$(u32 "$SRC" $((R + 4)))
    TOFF=$(u32 "$SRC" $((R + 8)))
    TLEN=$(u32 "$SRC" $((R + 12)))
    DREC=$((12 + OUTI * 16))

    dd if="$SRC" bs=1 skip="$R" count=4 of="$OUT" bs=1 seek="$DREC" conv=notrunc 2>/dev/null
    wr_u32 "$CKS" "$OUT" $((DREC + 4))
    wr_u32 "$POS" "$OUT" $((DREC + 8))
    wr_u32 "$TLEN" "$OUT" $((DREC + 12))

    tail -c +$((TOFF + 1)) "$SRC" 2>/dev/null | head -c "$TLEN" >> "$OUT"

    PAD=$(( $(align4 "$TLEN") - TLEN ))
    [ "$PAD" -gt 0 ] && dd if=/dev/zero bs=1 count="$PAD" >> "$OUT" 2>/dev/null

    POS=$((POS + $(align4 "$TLEN")))
    OUTI=$((OUTI + 1))
done <<EOF
$KEEP
EOF

# ---------- 3. 结果 ----------
NEW=$(stat -c %s "$OUT" 2>/dev/null || echo 0)
if [ "$NEW" -le 0 ]; then
    rm -f "$OUT"
    echo '{"ok":false,"error":"生成失败"}'
    exit 1
fi

SAVED=$((ORIG - NEW))
PCT=0
[ "$ORIG" -gt 0 ] && PCT=$(( SAVED * 100 / ORIG ))

printf '{"ok":true,"file":%s,"orig":%s,"new":%s,"saved":%s,"percent":%s,"kept":%s,"dropped":%s,"mode":%s,"text":%s}\n' \
    "$(jstr "$(basename "$OUT")")" "$ORIG" "$NEW" "$SAVED" "$PCT" "$KEEPN" \
    "$(jstr "$(printf '%s' "$DROPPED" | sed 's/ $//')")" "$(jstr "$MODE")" \
    "$(jstr "原 ${ORIG} B → 新 ${NEW} B
省 ${SAVED} B（${PCT}%）· 移除表：$(printf '%s' "$DROPPED" | sed 's/ $//')
共保留 ${KEEPN} 个表。产物在 tools-out/，可导入字体库。")"
