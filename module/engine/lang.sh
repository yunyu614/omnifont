#!/system/bin/sh
# OmniFont - 字体语言判定
#
# 用法：sh engine/lang.sh <font-file> → latin | cjk | both | min | unknown
#
# 为什么需要：
#   fonts.xml 里 sans-serif 家族第一位的槽位（Roboto-Regular.ttf 等）必须是西文。
#   中文字体自带西文字形，若占用西文首位槽位会把西文覆盖成中文字体的西文设计
#   （FontMM issue #6 记录过这个坑）。
#   要判断一个字体适合放哪个槽位，必须先知道它覆盖什么语言。
#
# 判定依据：cmap 的 latin / cjk 覆盖率
#   latin >= 60% 且 cjk < 20%  → latin
#   cjk   >= 60% 且 latin < 60% → cjk
#   两者都 >= 60%              → both
#   latin >= 20% 或 cjk >= 20%  → min
#   其余                        → unknown

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}
F="$1"
[ -f "$F" ] || { echo "unknown"; exit 1; }

CACHE="$MODDIR/config/lang-cache.tsv"
mkdir -p "$MODDIR/config" 2>/dev/null

# 缓存命中：路径 + mtime + 大小 三者都匹配才算
KEY=$(printf '%s' "$F" | md5sum 2>/dev/null | cut -d' ' -f1)
MT=$(stat -Lc %Y "$F" 2>/dev/null || echo 0)
SZ=$(stat -Lc %s "$F" 2>/dev/null || echo 0)
case "$KEY" in ????????????????????????????????) ;; *) KEY="nokey" ;; esac

if [ -f "$CACHE" ] && [ "$KEY" != "nokey" ]; then
    HIT=$(awk -F'\t' -v k="$KEY" -v m="$MT" -v s="$SZ" '$1==k && $2==m && $3==s {print $4; exit}' "$CACHE" 2>/dev/null)
    [ -n "$HIT" ] && { echo "$HIT"; exit 0; }
fi

R=$(timeout 25 sh "$MODDIR/font/engine.sh" unicode "$F" 2>/dev/null)
LAT=$(printf '%s' "$R" | sed -n 's/.*"latin":\([0-9]*\).*/\1/p')
CJKV=$(printf '%s' "$R" | sed -n 's/.*"cjk":\([0-9]*\).*/\1/p')
[ -n "$LAT" ] || LAT=0
[ -n "$CJKV" ] || CJKV=0

if [ "$LAT" -ge 60 ] 2>/dev/null && [ "$CJKV" -ge 60 ] 2>/dev/null; then
    LANG_TAG="both"
elif [ "$CJKV" -ge 60 ] 2>/dev/null && [ "$LAT" -lt 60 ] 2>/dev/null; then
    LANG_TAG="cjk"
elif [ "$LAT" -ge 60 ] 2>/dev/null && [ "$CJKV" -lt 20 ] 2>/dev/null; then
    LANG_TAG="latin"
elif [ "$LAT" -ge 20 ] 2>/dev/null || [ "$CJKV" -ge 20 ] 2>/dev/null; then
    LANG_TAG="min"
else
    LANG_TAG="unknown"
fi

# 写缓存（覆盖同 key 的旧行）
if [ "$KEY" != "nokey" ]; then
    TMP="$CACHE.tmp.$$"
    if [ -f "$CACHE" ]; then
        awk -F'\t' -v k="$KEY" '$1!=k' "$CACHE" > "$TMP" 2>/dev/null
    else
        : > "$TMP"
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$KEY" "$MT" "$SZ" "$LANG_TAG" "$LAT" "$CJKV" >> "$TMP"
    mv -f "$TMP" "$CACHE" 2>/dev/null
fi

echo "$LANG_TAG"
