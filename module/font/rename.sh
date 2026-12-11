#!/system/bin/sh
# OmniFont - 字体内部名称改写
#
# 用法：sh font/rename.sh <font-file> <new-name> [out-file]
#
# 为什么需要：
#   HyperOS / MIUI 的 fonts.xml 用 postScriptName 匹配字体：
#     <font weight="100" postScriptName="MiSansVF">MiSansVF_Overlay.ttf
#   把任意字体的文件替换到该槽位后，如果字体内部的 PostScript 名
#   （name 表 nameID=6）不是 MiSansVF，minikin 不会把它当成该家族的成员，
#   系统继续用回退字体 —— 表现为「挂载成功但字体没变」。
#
#   因此只改写 nameID=6（PostScript name）；保留 family/full name，避免
#   把字体家族元数据也改成 MiSansVF，造成应用按家族/样式选择时发生冲突。
#
# 实现：直接覆盖 name 表里的字符串。目标名比原名短时补零，
# 比原名长时拒绝（不重建 name 表，避免破坏字符串池偏移）。
#
# 安全性：先复制到 out-file 再改，原文件不动。

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}
. "$MODDIR/bin/lib-sfnt.sh" 2>/dev/null

SRC="$1"
NEW="$2"
OUT="$3"

[ -f "$SRC" ] || { echo '{"ok":false,"error":"源文件不存在"}'; exit 1; }
[ -n "$NEW" ] || { echo '{"ok":false,"error":"缺少新名称"}'; exit 1; }
# TTC 是集合容器，不能把 TTC 头部当成单个 SFNT 的表目录处理。
# 当前改名器只安全支持独立 TTF/OTF；拒绝不完整处理，避免假成功。
if is_ttc "$SRC"; then
    echo '{"ok":false,"error":"暂不支持直接改写 TTC，请先转换为独立 TTF/OTF"}'
    exit 1
fi
[ -n "$OUT" ] || OUT="$SRC"

# 目标名只允许 ASCII 可见字符（PostScript 名规范）
case "$NEW" in
    *[!A-Za-z0-9._-]*) echo '{"ok":false,"error":"名称只能含字母数字._-"}'; exit 1 ;;
esac

# 原地改：先复制到临时文件，改完再替换，避免 cp 自己复制自己
if [ "$OUT" = "$SRC" ]; then
    TMP="$SRC.tmp.$$"
    cp -f "$SRC" "$TMP" 2>/dev/null || { echo '{"ok":false,"error":"无法创建临时文件"}'; exit 1; }
    F="$TMP"
    INPLACE=1
else
    cp -f "$SRC" "$OUT" 2>/dev/null || { echo '{"ok":false,"error":"无法写入输出文件"}'; exit 1; }
    F="$OUT"
    INPLACE=0
fi

# ---- 定位 name 表 ----
r=$(find_table "$F" "name" 0 2>/dev/null) || {
    [ "$INPLACE" = "1" ] && rm -f "$TMP" 2>/dev/null
    [ "$INPLACE" = "0" ] && rm -f "$OUT" 2>/dev/null
    echo '{"ok":false,"error":"无 name 表"}'; exit 1
}
set -- $r
NOFF=$1
NLEN=$2

FMT=$(u16 "$F" "$NOFF")
CNT=$(u16 "$F" $((NOFF + 2)))
SOFF=$(u16 "$F" $((NOFF + 4)))   # 字符串池相对 name 表起点的偏移
[ "$CNT" -gt 0 ] 2>/dev/null || { echo '{"ok":false,"error":"name 记录数为零"}'; exit 1; }
[ "$CNT" -lt 2000 ] 2>/dev/null || { echo '{"ok":false,"error":"name 记录数异常"}'; exit 1; }

NEWLEN=${#NEW}
changed=0
skipped=0

i=0
while [ "$i" -lt "$CNT" ]; do
    # NameRecord: platformID(2) encodingID(2) languageID(2) nameID(2) length(2) offset(2)
    rec=$((NOFF + 6 + i * 12))
    pid=$(u16 "$F" "$rec")
    eid=$(u16 "$F" $((rec + 2)))
    lid=$(u16 "$F" $((rec + 4)))
    nid=$(u16 "$F" $((rec + 6)))
    slen=$(u16 "$F" $((rec + 8)))
    soff=$(u16 "$F" $((rec + 10)))

    # 只改 6(PostScript)。nameID 1/4 保留原值；它们可能与其他 name
    # 记录共享字符串池偏移，批量覆盖会污染家族/全名元数据。
    [ "$nid" = "6" ] || { i=$((i + 1)); continue; }

    strpos=$((NOFF + SOFF + soff))

    # platform 0/3 = Unicode/Windows，字符串是 UTF-16BE；platform 1 = Mac，ASCII。
    case "$pid" in
        3|0)
            need=$((NEWLEN * 2))
            if [ "$slen" -lt "$need" ] 2>/dev/null; then
                skipped=$((skipped + 1))
            else
                # 写 UTF-16BE，剩余补 0x0000
                j=0
                while [ "$j" -lt "$NEWLEN" ]; do
                    ch=$(printf '%s' "$NEW" | cut -c$((j + 1)))
                    code=$(printf '%d' "'$ch" 2>/dev/null || echo 0)
                    wr_u16 "$code" "$F" $((strpos + j * 2))
                    j=$((j + 1))
                done
                # NameRecord.length 必须同步更新；仅补 NUL 不会改变按 length 读取的结果。
                wr_u16 "$need" "$F" $((rec + 8))
                # 剩余空间清零
                k=$((NEWLEN * 2))
                while [ "$k" -lt "$slen" ]; do
                    wr_u16 0 "$F" $((strpos + k))
                    k=$((k + 2))
                done
                changed=$((changed + 1))
            fi
            ;;
        1)
            if [ "$slen" -lt "$NEWLEN" ] 2>/dev/null; then
                skipped=$((skipped + 1))
            else
                printf '%s' "$NEW" | dd of="$F" bs=1 seek="$strpos" conv=notrunc 2>/dev/null
                # NameRecord.length 必须同步更新。
                wr_u16 "$NEWLEN" "$F" $((rec + 8))
                # 剩余补 0
                k=$NEWLEN
                while [ "$k" -lt "$slen" ]; do
                    printf '\000' | dd of="$F" bs=1 seek=$((strpos + k)) conv=notrunc 2>/dev/null
                    k=$((k + 1))
                done
                changed=$((changed + 1))
            fi
            ;;
        *)
            skipped=$((skipped + 1))
            ;;
    esac

    i=$((i + 1))
done

if [ "$changed" -eq 0 ]; then
    [ "$INPLACE" = "1" ] && rm -f "$TMP" 2>/dev/null
    [ "$INPLACE" = "0" ] && rm -f "$OUT" 2>/dev/null
    printf '{"ok":false,"error":"没有可改写的 name 记录","skipped":%d}\n' "$skipped"
    exit 1
fi

# 必须验证 nameID=6（PostScript name）确实改成目标名。
# 仅改 family/full name 而未改 PostScript name，系统仍可能回退到默认字体。
AFTER=$(name_field "$F" 6 2>/dev/null)
if [ "$AFTER" != "$NEW" ]; then
    [ "$INPLACE" = "1" ] && rm -f "$TMP" 2>/dev/null
    [ "$INPLACE" = "0" ] && rm -f "$OUT" 2>/dev/null
    printf '{"ok":false,"error":"PostScript 名称校验失败","expected":"%s","actual":"%s","changed":%d,"skipped":%d}\n' "$NEW" "$AFTER" "$changed" "$skipped"
    exit 1
fi

# 原地模式：只有校验通过后才用临时文件转正
if [ "$INPLACE" = "1" ]; then
    mv -f "$TMP" "$SRC" 2>/dev/null || { rm -f "$TMP" 2>/dev/null; echo '{"ok":false,"error":"替换原文件失败"}'; exit 1; }
    F="$SRC"
fi

printf '{"ok":true,"file":"%s","newName":"%s","changed":%d,"skipped":%d,"postscriptAfter":"%s"}\n' \
    "$(printf '%s' "$OUT" | sed 's/\\/\\\\/g; s/"/\\"/g')" "$NEW" "$changed" "$skipped" \
    "$(printf '%s' "$AFTER" | sed 's/\\/\\\\/g; s/"/\\"/g')"
