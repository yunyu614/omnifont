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
#   faces       TTC 逐面验证（每面独立检查，报告损坏面序号）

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
    # nameID: 1 = family, 2 = subfamily, 4 = full name, 6 = PostScript
    # 原来漏传 nameID，name_field 拿到空参数直接失败，family 永远读不到。
    name_field "$F" 1 2>/dev/null || echo ""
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

# cmap 简化检查：确认存在 cmap 表且 format 4 子表结构合理
_cmap_ok() {
    r=$(find_table "$F" "cmap" 0 2>/dev/null) || { echo 0; return; }
    set -- $r
    off=$1
    [ -n "$off" ] || { echo 0; return; }
    n=$(u16 "$F" $((off + 2)) 2>/dev/null || echo 0)
    [ "$n" -gt 0 ] 2>/dev/null || { echo 0; return; }
    # 读第一个子表的 platform/encoding/offset
    sub=$(u32 "$F" $((off + 4 + 4)) 2>/dev/null || echo 0)
    [ "$sub" -gt 0 ] 2>/dev/null || { echo 0; return; }
    fmt=$(u16 "$F" $((off + sub)) 2>/dev/null || echo 0)
    case "$fmt" in
        4|12) echo 1 ;;
        *)    echo 0 ;;
    esac
}

_esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g; s/	/\\t/g' 2>/dev/null; }

# TTC 逐面验证：每个面独立检查表目录、名称、字重、字形数
# 任一面损坏时报告具体面序号，不把含损坏面的 TTC 判为完全可用
_faces_report() {
    N=$(_faces)
    SZ=$(_size)
    [ -n "$N" ] && [ "$N" -ge 1 ] 2>/dev/null || { echo '{"ok":false,"error":"面数读取失败"}'; return 1; }
    printf '{"ok":true,"faces":%d,"size":%d,"items":[' "$N" "$SZ"
    i=0
    badfaces=""
    while [ "$i" -lt "$N" ]; do
        base=$(_face_offset "$i")
        t=$(num_tables "$F" "$base" 2>/dev/null)
        bad=""; err=""
        if [ -z "$t" ] || [ "$t" -lt 1 ] 2>/dev/null; then
            bad=1; err="表数为零"
        elif [ "$t" -gt 100 ] 2>/dev/null; then
            bad=1; err="表数异常($t)"
        else
            j=0
            while [ "$j" -lt "$t" ]; do
                off=$((base + 12 + 16 * j + 8))
                O=$(u32 "$F" "$off" 2>/dev/null || echo 0)
                L=$(u32 "$F" $((off + 4)) 2>/dev/null || echo 0)
                if [ "$O" -lt 0 ] 2>/dev/null || [ "$L" -lt 0 ] 2>/dev/null || [ $((O + L)) -gt "$SZ" ] 2>/dev/null; then
                    bad=1; err="表目录越界(第${j}表)"
                    break
                fi
                j=$((j + 1))
            done
        fi
        fam=$(name_field "$F" 1 "$base" 2>/dev/null || echo "")
        sub=$(name_field "$F" 2 "$base" 2>/dev/null || echo "")
        ps=$(name_field "$F" 6 "$base" 2>/dev/null || echo "")
        w=$(font_weight "$F" "$base" 2>/dev/null || echo 0)
        g=$(glyph_count "$F" "$base" 2>/dev/null || echo 0)
        [ -z "$w" ] && w=0
        [ -z "$g" ] && g=0
        gover=0
        [ "$g" = "65535" ] 2>/dev/null && gover=1
        [ -z "$t" ] && t=0
        [ "$bad" = "1" ] && badfaces="$badfaces $i"
        [ "$i" -gt 0 ] && printf ','
        printf '{"face":%d,"family":"%s","subfamily":"%s","postscript":"%s","weight":%s,"glyphs":%s,"glyphOverflow":%s,"tables":%s,"ok":%s,"error":"%s"}' \
            "$i" "$(_esc "$fam")" "$(_esc "$sub")" "$(_esc "$ps")" "$w" "$g" "$gover" "$t" \
            "$([ -z "$bad" ] && echo true || echo false)" "$(_esc "$err")"
        i=$((i + 1))
    done
    printf ']}
'
    [ -n "$badfaces" ] && return 1
    return 0
}

_coverage() {
    # 只用字形数量级判断（name 表扫描在 230 个槽位上太慢，实测拖到分钟级）。
    # CJK 字体字形通常 > 8000，纯拉丁常在 500~3000。
    G=$(glyph_count "$F" 2>/dev/null || echo 0)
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
        printf '{"ok":true,"file":"%s","format":"%s","size":%s,"tables":%s,"weight":%s,"glyphs":%s,"variable":%s,"faces":%s,"name":"%s","coverage":"%s","cmapOk":%s}\n' \
            "$(printf '%s' "$F" | sed 's/\\/\\\\/g; s/"/\\"/g')" \
            "$(_fmt)" "$(_size)" "$(num_tables "$F" 0)" \
            "$(font_weight "$F" 2>/dev/null || echo 400)" \
            "$(glyph_count "$F" 2>/dev/null || echo 0)" \
            "$(is_variable "$F" >/dev/null 2>&1 && echo 1 || echo 0)" \
            "$(_faces)" \
            "$(printf '%s' "$(_name_field)" | sed 's/\\/\\\\/g; s/"/\\"/g')" \
            "$(_coverage)" "$(_cmap_ok)"
        ;;
    weight)    font_weight "$F" 2>/dev/null || echo 400 ;;
    glyphs)    glyph_count "$F" 2>/dev/null || echo 0 ;;
    variable)  is_variable "$F" >/dev/null 2>&1 && echo 1 || echo 0 ;;
    ttc-faces) _faces ;;
    validate)  _validate ;;
    coverage)  _coverage ;;
    cmap)      _cmap_ok ;;
    faces)     _faces_report ;;
    format)    _fmt ;;
    *)
        echo "用法: font/engine.sh info|weight|glyphs|variable|faces|validate|coverage|cmap|format <file>"
        ;;
esac
