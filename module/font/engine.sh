#!/system/bin/sh
# OmniFont Font Engine - 统一字体解析入口
#
# 用法：sh font/engine.sh <cmd> <file> [arg]
#
# 命令：
#   info        基本信息 JSON（格式/表数/字重/字形数/可变/TTC面数/name）
#   weight      字重数值
#   glyphs      字形数量
#   variable    是否可变字体（0/1）
#   ttc-faces   TTC 面数（非 TTC 返回 1）
#   validate    完整性校验（表偏移是否越界）
#   coverage    字符覆盖粗判（latin / cjk / both / unknown）

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}
. "$MODDIR/bin/lib-sfnt.sh" 2>/dev/null

F="$2"
[ -f "$F" ] || { echo '{"ok":false,"error":"文件不存在"}'; exit 1; }

_size() { stat -c %s "$F" 2>/dev/null || echo 0; }

_fmt() {
    V=$(sfnt_ver "$F" 2>/dev/null)
    case "$V" in
        74746366) echo "TTC" ;;
        00010000) echo "TTF" ;;
        4f54544f) echo "OTF" ;;
        74727565) echo "TTF" ;;
        *) echo "unknown($V)" ;;
    esac
}

_faces() {
    if is_ttc "$F"; then
        u32 "$F" 8      # TTC header: version(4) numFonts(4)? 实际 ttcf: tag(4) version(4) numFonts(4)
    else
        echo 1
    fi
}

# TTC 面偏移（第 N 面，0 基）
_face_offset() {
    n="$1"
    is_ttc "$F" || { echo 0; return; }
    # ttcf header: tag(4) ver(4) numFonts(4) offsets[4*n]
    u32 "$F" $((12 + 4 * n))
}

_name_field() {
    name_field "$F" 2>/dev/null || echo ""
}

_validate() {
    # 表目录完整性：每个表的 offset+length 不能超过文件大小
    SZ=$(_size)
    N=$(num_tables "$F" 0)
    [ -n "$N" ] && [ "$N" -gt 0 ] 2>/dev/null || { echo '{"ok":false,"error":"表数为零"}'; return 1; }
    [ "$N" -lt 100 ] 2>/dev/null || { echo '{"ok":false,"error":"表数异常"}'; return 1; }
    bad=0
    i=0
    while [ "$i" -lt "$N" ]; do
        off=$((12 + 16 * i + 8))
        O=$(u32 "$F" "$off")
        L=$(u32 "$F" $((off + 4)))
        [ "$O" -ge 0 ] && [ "$L" -ge 0 ] 2>/dev/null || { bad=1; break; }
        [ $((O + L)) -le "$SZ" ] 2>/dev/null || { bad=1; break; }
        i=$((i + 1))
    done
    if [ "$bad" = "1" ]; then
        echo '{"ok":false,"error":"表偏移越界"}'
    else
        echo '{"ok":true,"tables":'"$N"',"size":'"$SZ"'}'
    fi
}

_coverage() {
    # 粗判：字形数 + name 表族名。
    # 不解析 cmap（Shell 解析二进制格式不可靠），改用字形数量级做区分：
    #   CJK 字体字形数通常 > 8000，纯拉丁字体常在 1000~3000。
    G=$(glyph_count "$F" 2>/dev/null || echo 0)
    NM=$(_name_field)
    case "$NM" in
        *CJK*|*Han*|*Hei*|*Song*|*Kai*|*Ming*|*YaHei*|*PingFang*|*Source\ Han*) echo "cjk"; return ;;
    esac
    if [ "$G" -ge 8000 ] 2>/dev/null; then
        echo "cjk"
    elif [ "$G" -ge 500 ] 2>/dev/null; then
        echo "latin"
    else
        echo "unknown"
    fi
}

case "$1" in
    info)
        printf '{"ok":true,"file":"%s","format":"%s","size":%s,"tables":%s,"weight":%s,"glyphs":%s,"variable":%s,"faces":%s,"name":"%s","coverage":"%s"}\n' \
            "$(printf '%s' "$F" | sed 's/\\/\\\\/g; s/"/\\"/g')" \
            "$(_fmt)" "$(_size)" "$(num_tables "$F" 0)" \
            "$(font_weight "$F" 2>/dev/null || echo 400)" \
            "$(glyph_count "$F" 2>/dev/null || echo 0)" \
            "$(is_variable "$F" >/dev/null 2>&1 && echo 1 || echo 0)" \
            "$(_faces)" \
            "$(printf '%s' "$(_name_field)" | sed 's/\\/\\\\/g; s/"/\\"/g')" \
            "$(_coverage)"
        ;;
    weight)    font_weight "$F" 2>/dev/null || echo 400 ;;
    glyphs)    glyph_count "$F" 2>/dev/null || echo 0 ;;
    variable)  is_variable "$F" >/dev/null 2>&1 && echo 1 || echo 0 ;;
    faces)     _faces ;;
    ttc-faces) _faces ;;
    validate)  _validate ;;
    coverage)  _coverage ;;
    format)    _fmt ;;
    *)
        echo "用法: font/engine.sh info|weight|glyphs|variable|faces|validate|coverage|format <file>"
        ;;
esac
