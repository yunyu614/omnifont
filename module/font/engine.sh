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
#   unicode     Unicode 覆盖（按 script 范围统计百分比）

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}
. "$MODDIR/bin/lib-sfnt.sh" 2>/dev/null

F="$2"
[ -f "$F" ] || { echo '{"ok":false,"error":"文件不存在"}'; exit 1; }

# -L 跟随软链：/system/fonts 下的槽位普遍是软链，
# 直接 stat 拿到的是链接本身大小（33 字节），不是字体文件大小
_size() { stat -Lc %s "$F" 2>/dev/null || echo 0; }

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
    name_field "$F" 1 "$(_face_offset 0)" 2>/dev/null || echo ""
}

# Restrict diagnostic work and verify the entire container header before reading offsets.
_container_count() {
    if is_ttc "$F"; then
        _version=$(rd32 "$F" 4)
        case "$_version" in 00010000|00020000) ;; *) return 1 ;; esac
        _count=$(_faces)
        [ "$_count" -ge 1 ] && [ "$_count" -le 64 ] || return 1
        _min=$((12 + 4 * _count))
        [ "$_version" != 00020000 ] || _min=$((_min + 12))
        [ "$_min" -le "$SZ" ] || return 1
        printf '%s %s\n' "$_count" "$_min"
    else
        printf '1 0\n'
    fi
}

# Validate directory bounds before reading any record. Use subtraction to
# avoid overflowing shell arithmetic when testing large unsigned offsets.
_check_face() {
    t=0; err=
    if ! { [ "$base" -ge "$MIN_BASE" ] && [ "$base" -le "$((SZ - 12))" ]; }; then
        err='SFNT face header 越界'; return 1
    fi
    case "$(rd32 "$F" "$base")" in 00010000|4f54544f|74727565) ;; *)
        err='SFNT face 签名无效'; return 1 ;; esac
    t=$(num_tables "$F" "$base")
    if ! { [ "$t" -ge 1 ] && [ "$t" -le 100 ]; }; then
        err='SFNT 表数量异常'; return 1
    fi
    if [ "$((12 + t * 16))" -gt "$((SZ - base))" ]; then
        err='SFNT 表目录越界'; return 1
    fi
    j=0
    while [ "$j" -lt "$t" ]; do
        rec=$((base + 12 + j * 16))
        off=$(u32 "$F" $((rec + 8)))
        len=$(u32 "$F" $((rec + 12)))
        if ! { [ "$off" -ge 0 ] && [ "$off" -le "$SZ" ] && [ "$len" -ge 0 ] && [ "$len" -le "$((SZ - off))" ]; }; then
            err='SFNT 表数据越界'; return 1
        fi
        j=$((j + 1))
    done
}

_validate() {
    SZ=$(_size)
    _container=$(_container_count) || { echo '{"ok":false,"error":"TTC 容器头无效或面数超出安全范围"}'; return 1; }
    N=${_container% *}; MIN_BASE=${_container#* }
    i=0; total=0; items=""
    while [ "$i" -lt "$N" ]; do
        base=$(_face_offset "$i")
        _check_face || { printf '{"ok":false,"error":"%s","face":%s}\n' "$err" "$i"; return 1; }
        [ -n "$items" ] && items="$items,"
        items="$items{\"face\":$i,\"tables\":$t}"
        total=$((total + t))
        i=$((i + 1))
    done
    printf '{"ok":true,"faces":%s,"tablesTotal":%s,"size":%s,"items":[%s]}\n' "$N" "$total" "$SZ" "$items"
}

# cmap 结构检查：遍历全部 encoding records，接受结构完整的 format 4/12。
# 这只证明 cmap 子表结构可读，不代表目标 Unicode 字符一定有非零 glyph。
_cmap_ok() {
    base=$(_face_offset 0)
    r=$(find_table "$F" "cmap" "$base" 2>/dev/null) || { echo 0; return; }
    set -- $r
    coff=$1; clen=$2
    [ -n "$clen" ] && [ "$clen" -ge 4 ] 2>/dev/null || { echo 0; return; }
    SZ=$(_size)
    [ $((coff + clen)) -le "$SZ" ] 2>/dev/null || { echo 0; return; }
    n=$(u16 "$F" $((coff + 2)) 2>/dev/null || echo 0)
    [ "$n" -ge 1 ] 2>/dev/null && [ "$n" -le 128 ] 2>/dev/null || { echo 0; return; }
    [ $((4 + n * 8)) -le "$clen" ] 2>/dev/null || { echo 0; return; }
    i=0
    while [ "$i" -lt "$n" ]; do
        rec=$((coff + 4 + i * 8))
        sub=$(u32 "$F" $((rec + 4)) 2>/dev/null || echo 0)
        if [ "$sub" -ge 0 ] 2>/dev/null && [ $((sub + 4)) -le "$clen" ] 2>/dev/null; then
            fmt=$(u16 "$F" $((coff + sub)) 2>/dev/null || echo 0)
            case "$fmt" in
                4)
                    slen=$(u16 "$F" $((coff + sub + 2)) 2>/dev/null || echo 0)
                    [ "$slen" -ge 16 ] 2>/dev/null && [ $((sub + slen)) -le "$clen" ] 2>/dev/null && { echo 1; return; }
                    ;;
                12)
                    slen=$(u32 "$F" $((coff + sub + 4)) 2>/dev/null || echo 0)
                    [ "$slen" -ge 16 ] 2>/dev/null && [ $((sub + slen)) -le "$clen" ] 2>/dev/null && { echo 1; return; }
                    ;;
            esac
        fi
        i=$((i + 1))
    done
    echo 0
}

_esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g; s/	/\\t/g' 2>/dev/null; }

# TTC 逐面验证：每个面独立检查表目录、名称、字重、字形数
# 任一面损坏时报告具体面序号，不把含损坏面的 TTC 判为完全可用
_faces_report() {
    SZ=$(_size)
    _container=$(_container_count) || { echo '{"ok":false,"error":"TTC 容器头无效或面数超出安全范围"}'; return 1; }
    N=${_container% *}; MIN_BASE=${_container#* }
    i=0; badfaces=""; items=""
    while [ "$i" -lt "$N" ]; do
        base=$(_face_offset "$i")
        bad=""; fam=""; sub=""; ps=""; w=0; g=0
        if _check_face; then
            fam=$(name_field "$F" 1 "$base" 2>/dev/null || echo "")
            sub=$(name_field "$F" 2 "$base" 2>/dev/null || echo "")
            ps=$(name_field "$F" 6 "$base" 2>/dev/null || echo "")
            w=$(font_weight "$F" "$base" 2>/dev/null || echo 0)
            g=$(glyph_count "$F" "$base" 2>/dev/null || echo 0)
        else
            bad=1
        fi
        [ -z "$w" ] && w=0
        [ -z "$g" ] && g=0
        gover=0
        [ "$g" = "65535" ] 2>/dev/null && gover=1
        [ -z "$t" ] && t=0
        [ "$bad" = "1" ] && badfaces="$badfaces $i"
        [ "$i" -gt 0 ] && items="$items,"
        item=$(printf '{"face":%d,"family":"%s","subfamily":"%s","postscript":"%s","weight":%s,"glyphs":%s,"glyphOverflow":%s,"tables":%s,"ok":%s,"error":"%s"}' \
            "$i" "$(_esc "$fam")" "$(_esc "$sub")" "$(_esc "$ps")" "$w" "$g" "$gover" "$t" \
            "$([ -z "$bad" ] && echo true || echo false)" "$(_esc "$err")")
        items="$items$item"
        i=$((i + 1))
    done
    printf '{"ok":%s,"faces":%d,"size":%d,"items":[%s]}\n' \
        "$([ -z "$badfaces" ] && echo true || echo false)" "$N" "$SZ" "$items"
    [ -n "$badfaces" ] && return 1
    return 0
}

# Unicode 覆盖：按 cmap 码位范围统计各 script 覆盖率
# 优先 format 12（全 Unicode），退回 format 4（BMP）
_unicode_coverage() {
    # TTC 的 cmap 在第一个面的表目录里，不能用绝对 0
    base=$(_face_offset 0 2>/dev/null || echo 0)
    [ -n "$base" ] || base=0
    r=$(find_table "$F" "cmap" "$base" 2>/dev/null) || { echo '{"ok":false,"error":"无 cmap 表"}'; return 1; }
    set -- $r
    coff=$1; clen=$2
    [ -n "$clen" ] && [ "$clen" -gt 16 ] 2>/dev/null || { echo '{"ok":false,"error":"cmap 表长度异常"}'; return 1; }

    # 一次性 dump cmap 表为十进制字节流，交给 awk 解析。
    # 旧实现每组调 u32（xxd fork），15284 组要 86 秒；这里只有 1 次 dd + 1 次 od。
    TMPROOT="$MODDIR/tmp"
    mkdir -p "$TMPROOT" 2>/dev/null || { echo '{"ok":false,"error":"无法创建字体解析临时目录"}'; return 1; }
    chmod 0700 "$TMPROOT" 2>/dev/null
    TMP="$TMPROOT/omnifont_cmap.$$"
    dd if="$F" bs=1 skip="$coff" count="$clen" 2>/dev/null | od -An -tu1 -v > "$TMP" 2>/dev/null

    awk -v total="$clen" '
    BEGIN {
        # Script 范围（与任务书一致）
        RS_=32;   RE_=591
        # 用数组存范围
        split("32:591:latin 880:1023:greek 1024:1279:cyrillic 1424:1535:hebrew 1536:1791:arabic 8192:11263:symbols 12352:12543:kana 19968:40959:cjk 44032:55215:hangul 127744:129791:emoji", R, " ")
        nR = 10
        for (i = 1; i <= nR; i++) {
            split(R[i], pv, ":")
            rstart[i] = pv[1]; rend[i] = pv[2]; rname[i] = pv[3]
            hit[i] = 0
        }
    }
    { for (i = 1; i <= NF; i++) b[n++] = $i + 0 }
    END {
        if (n < 16) { print "{\"ok\":false,\"error\":\"cmap 数据不足\"}"; exit 1 }
        # 在表内扫描子表：offset(4) len(2) ver(2)，直到找 format 4 或 12
        # cmap header: version(2) numTables(2)
        ntab = b[2] * 256 + b[3]
        off4 = -1; off12 = -1
        for (t = 0; t < ntab; t++) {
            sp0 = 4 + t * 8
            if (sp0 + 7 >= n) break
            soff = ((b[sp0+4]*256 + b[sp0+5])*256 + b[sp0+6])*256 + b[sp0+7]
            if (soff + 3 >= n) continue
            fmt = b[soff]*256 + b[soff+1]
            if (fmt == 12 && off12 < 0) off12 = soff
            if (fmt == 4  && off4  < 0) off4  = soff
        }
        fmt = 0; cnt = 0
        if (off12 >= 0) {
            fmt = 12
            ng = (((b[off12+12]*256 + b[off12+13])*256 + b[off12+14])*256 + b[off12+15])
            cnt = ng
            cap = (ng > 100000) ? 100000 : ng
            for (g = 0; g < cap; g++) {
                gp = off12 + 16 + g * 12
                if (gp + 7 >= n) break
                gs = (((b[gp]*256 + b[gp+1])*256 + b[gp+2])*256 + b[gp+3])
                ge = (((b[gp+4]*256 + b[gp+5])*256 + b[gp+6])*256 + b[gp+7])
                addRange(gs, ge)
            }
        } else if (off4 >= 0) {
            fmt = 4
            segx2 = b[off4+6]*256 + b[off4+7]
            segs = int(segx2 / 2)
            cnt = segs
            for (g = 0; g < segs; g++) {
                ep = off4 + 14 + g * 2
                sp = off4 + 16 + segs * 2 + g * 2
                if (ep + 1 >= n || sp + 1 >= n) break
                ec = b[ep]*256 + b[ep+1]
                sc = b[sp]*256 + b[sp+1]
                if (sc > ec) continue
                addRange(sc, ec)
            }
        } else {
            print "{\"ok\":false,\"error\":\"没有可用的 cmap 子表（format 4/12）\"}"
            exit 1
        }
        out = ""
        for (i = 1; i <= nR; i++) {
            tot = rend[i] - rstart[i] + 1
            pct = (tot > 0) ? int(hit[i] * 100 / tot) : 0
            if (pct > 100) pct = 100
            out = out (i > 1 ? "," : "") "\"" rname[i] "\":" pct
        }
        printf "{\"ok\":true,\"cmapFormat\":%d,\"entries\":%d,\"ranges\":{%s}}\n", fmt, cnt, out
    }
    function addRange(gs, ge,   i, a, b2, rs, re) {
        for (i = 1; i <= nR; i++) {
            rs = rstart[i] + 0; re = rend[i] + 0
            if (ge < rs || gs > re) continue
            a = (gs > rs) ? gs : rs
            b2 = (ge < re) ? ge : re
            if (b2 >= a) hit[i] += b2 - a + 1
        }
    }
    ' "$TMP" 2>/dev/null

    RC=$?
    rm -f "$TMP" 2>/dev/null
    return $RC
}

_coverage() {
    # TTC 的 cmap 在第一个面的表目录里，不能用绝对 0
    base=$(_face_offset 0 2>/dev/null || echo 0)
    [ -n "$base" ] || base=0
    r=$(find_table "$F" "cmap" "$base" 2>/dev/null) || { echo '{"ok":false,"error":"无 cmap 表"}'; return 1; }
    set -- $r
    coff=$1
    n=$(u16 "$F" $((coff + 2)) 2>/dev/null || echo 0)
    [ "$n" -gt 0 ] 2>/dev/null || { echo '{"ok":false,"error":"cmap 子表数为零"}'; return 1; }

    f12off=0; f4off=0; i=0
    while [ "$i" -lt "$n" ]; do
        rec=$((coff + 4 + i * 8))
        so=$(u32 "$F" $((rec + 4)) 2>/dev/null || echo 0)
        [ "$so" -gt 0 ] 2>/dev/null || { i=$((i + 1)); continue; }
        ftype=$(u16 "$F" $((coff + so)) 2>/dev/null || echo 0)
        case "$ftype" in
            12) [ "$f12off" = "0" ] && f12off=$((coff + so)) ;;
            4)  [ "$f4off" = "0" ] && f4off=$((coff + so)) ;;
        esac
        i=$((i + 1))
    done

    c1=0;c2=0;c3=0;c4=0;c5=0;c6=0;c7=0;c8=0;c9=0;c10=0
    if [ "$f12off" != "0" ]; then
        ng=$(u32 "$F" $((f12off + 12)) 2>/dev/null || echo 0)
        [ "$ng" -gt 0 ] 2>/dev/null || { echo '{"ok":false,"error":"format12 group 数为零"}'; return 1; }
        j=0; cap=$ng; [ "$cap" -gt 60000 ] 2>/dev/null && cap=60000
        while [ "$j" -lt "$cap" ]; do
            gp=$((f12off + 16 + j * 12))
            gs=$(u32 "$F" "$gp" 2>/dev/null || echo 0)
            ge=$(u32 "$F" $((gp + 4)) 2>/dev/null || echo 0)
            if [ "$((gs))" -le 591 ] && [ "$((ge))" -ge 32 ]; then
                a=$(( gs > 32 ? gs : 32 )); b=$(( ge < 591 ? ge : 591 )); c1=$((c1 + b - a + 1))
            fi
            if [ "$((gs))" -le 1023 ] && [ "$((ge))" -ge 880 ]; then
                a=$(( gs > 880 ? gs : 880 )); b=$(( ge < 1023 ? ge : 1023 )); c2=$((c2 + b - a + 1))
            fi
            if [ "$((gs))" -le 1279 ] && [ "$((ge))" -ge 1024 ]; then
                a=$(( gs > 1024 ? gs : 1024 )); b=$(( ge < 1279 ? ge : 1279 )); c3=$((c3 + b - a + 1))
            fi
            if [ "$((gs))" -le 1535 ] && [ "$((ge))" -ge 1424 ]; then
                a=$(( gs > 1424 ? gs : 1424 )); b=$(( ge < 1535 ? ge : 1535 )); c4=$((c4 + b - a + 1))
            fi
            if [ "$((gs))" -le 1791 ] && [ "$((ge))" -ge 1536 ]; then
                a=$(( gs > 1536 ? gs : 1536 )); b=$(( ge < 1791 ? ge : 1791 )); c5=$((c5 + b - a + 1))
            fi
            if [ "$((gs))" -le 11263 ] && [ "$((ge))" -ge 8192 ]; then
                a=$(( gs > 8192 ? gs : 8192 )); b=$(( ge < 11263 ? ge : 11263 )); c6=$((c6 + b - a + 1))
            fi
            if [ "$((gs))" -le 12543 ] && [ "$((ge))" -ge 12352 ]; then
                a=$(( gs > 12352 ? gs : 12352 )); b=$(( ge < 12543 ? ge : 12543 )); c7=$((c7 + b - a + 1))
            fi
            if [ "$((gs))" -le 40959 ] && [ "$((ge))" -ge 19968 ]; then
                a=$(( gs > 19968 ? gs : 19968 )); b=$(( ge < 40959 ? ge : 40959 )); c8=$((c8 + b - a + 1))
            fi
            if [ "$((gs))" -le 55215 ] && [ "$((ge))" -ge 44032 ]; then
                a=$(( gs > 44032 ? gs : 44032 )); b=$(( ge < 55215 ? ge : 55215 )); c9=$((c9 + b - a + 1))
            fi
            if [ "$((gs))" -le 129791 ] && [ "$((ge))" -ge 127744 ]; then
                a=$(( gs > 127744 ? gs : 127744 )); b=$(( ge < 129791 ? ge : 129791 )); c10=$((c10 + b - a + 1))
            fi
            j=$((j + 1))
        done
        fmt=12; cnt=$ng
    elif [ "$f4off" != "0" ]; then
        segx2=$(u16 "$F" $((f4off + 6)) 2>/dev/null || echo 0)
        segs=$((segx2 / 2))
        [ "$segs" -gt 0 ] 2>/dev/null || { echo '{"ok":false,"error":"format4 段数为零"}'; return 1; }
        j=0
        while [ "$j" -lt "$segs" ]; do
            eoff=$((f4off + 14 + j * 2))
            endc=$(u16 "$F" "$eoff" 2>/dev/null || echo 0)
            soff=$((f4off + 16 + segs * 2 + j * 2))
            startc=$(u16 "$F" "$soff" 2>/dev/null || echo 0)
            if [ "$((startc))" -le 591 ] && [ "$((endc))" -ge 32 ]; then
                a=$(( startc > 32 ? startc : 32 )); b=$(( endc < 591 ? endc : 591 )); c1=$((c1 + b - a + 1))
            fi
            if [ "$((startc))" -le 1023 ] && [ "$((endc))" -ge 880 ]; then
                a=$(( startc > 880 ? startc : 880 )); b=$(( endc < 1023 ? endc : 1023 )); c2=$((c2 + b - a + 1))
            fi
            if [ "$((startc))" -le 1279 ] && [ "$((endc))" -ge 1024 ]; then
                a=$(( startc > 1024 ? startc : 1024 )); b=$(( endc < 1279 ? endc : 1279 )); c3=$((c3 + b - a + 1))
            fi
            if [ "$((startc))" -le 1535 ] && [ "$((endc))" -ge 1424 ]; then
                a=$(( startc > 1424 ? startc : 1424 )); b=$(( endc < 1535 ? endc : 1535 )); c4=$((c4 + b - a + 1))
            fi
            if [ "$((startc))" -le 1791 ] && [ "$((endc))" -ge 1536 ]; then
                a=$(( startc > 1536 ? startc : 1536 )); b=$(( endc < 1791 ? endc : 1791 )); c5=$((c5 + b - a + 1))
            fi
            if [ "$((startc))" -le 11263 ] && [ "$((endc))" -ge 8192 ]; then
                a=$(( startc > 8192 ? startc : 8192 )); b=$(( endc < 11263 ? endc : 11263 )); c6=$((c6 + b - a + 1))
            fi
            if [ "$((startc))" -le 12543 ] && [ "$((endc))" -ge 12352 ]; then
                a=$(( startc > 12352 ? startc : 12352 )); b=$(( endc < 12543 ? endc : 12543 )); c7=$((c7 + b - a + 1))
            fi
            if [ "$((startc))" -le 40959 ] && [ "$((endc))" -ge 19968 ]; then
                a=$(( startc > 19968 ? startc : 19968 )); b=$(( endc < 40959 ? endc : 40959 )); c8=$((c8 + b - a + 1))
            fi
            if [ "$((startc))" -le 55215 ] && [ "$((endc))" -ge 44032 ]; then
                a=$(( startc > 44032 ? startc : 44032 )); b=$(( endc < 55215 ? endc : 55215 )); c9=$((c9 + b - a + 1))
            fi
            if [ "$((startc))" -le 129791 ] && [ "$((endc))" -ge 127744 ]; then
                a=$(( startc > 127744 ? startc : 127744 )); b=$(( endc < 129791 ? endc : 129791 )); c10=$((c10 + b - a + 1))
            fi
            j=$((j + 1))
        done
        fmt=4; cnt=$segs
    else
        echo '{"ok":false,"error":"没有可用的 cmap 子表（format 4/12）"}'
        return 1
    fi

    pct() { tot=$(( $2 - $1 + 1 )); [ "$tot" -gt 0 ] 2>/dev/null && echo $(( $3 * 100 / tot )) || echo 0; }
    printf '{"ok":true,"cmapFormat":%d,"entries":%d,"ranges":{"latin":%d,"greek":%d,"cyrillic":%d,"hebrew":%d,"arabic":%d,"symbols":%d,"kana":%d,"cjk":%d,"hangul":%d,"emoji":%d}}\n' \
        "$fmt" "$cnt" \
        "$(pct 32 591 $c1)" "$(pct 880 1023 $c2)" "$(pct 1024 1279 $c3)" \
        "$(pct 1424 1535 $c4)" "$(pct 1536 1791 $c5)" "$(pct 8192 11263 $c6)" \
        "$(pct 12352 12543 $c7)" "$(pct 19968 40959 $c8)" "$(pct 44032 55215 $c9)" \
        "$(pct 127744 129791 $c10)"
}

_coverage() {
    # TTC 的 cmap 在第一个面的表目录里，不能用绝对 0
    base=$(_face_offset 0 2>/dev/null || echo 0)
    [ -n "$base" ] || base=0
    r=$(find_table "$F" "cmap" "$base" 2>/dev/null) || { echo '{"ok":false,"error":"无 cmap 表"}'; return 1; }
    set -- $r
    coff=$1
    n=$(u16 "$F" $((coff + 2)) 2>/dev/null || echo 0)
    [ "$n" -gt 0 ] 2>/dev/null || { echo '{"ok":false,"error":"cmap 子表数为零"}'; return 1; }

    # 找 format 12 子表（platform 0/3, encoding 10）或 format 4
    f12off=0; f4off=0
    i=0
    while [ "$i" -lt "$n" ]; do
        rec=$((coff + 4 + i * 8))
        so=$(u32 "$F" $((rec + 4)) 2>/dev/null || echo 0)
        [ "$so" -gt 0 ] 2>/dev/null || { i=$((i + 1)); continue; }
        ftype=$(u16 "$F" $((coff + so)) 2>/dev/null || echo 0)
        case "$ftype" in
            12) [ "$f12off" = "0" ] && f12off=$((coff + so)) ;;
            4)  [ "$f4off" = "0" ] && f4off=$((coff + so)) ;;
        esac
        i=$((i + 1))
    done

    # 范围定义（start end label）
    RS="32 591 latin
880 1023 greek
1024 1279 cyrillic
1424 1535 hebrew
1536 1791 arabic
8192 11263 symbols
12352 12543 kana
19968 40959 cjk
44032 55215 hangul
127744 129791 emoji"
    # 累加器（10 个范围）
    c1=0;c2=0;c3=0;c4=0;c5=0;c6=0;c7=0;c8=0;c9=0;c10=0

    if [ "$f12off" != "0" ]; then
        ng=$(u32 "$F" $((f12off + 12)) 2>/dev/null || echo 0)
        [ "$ng" -gt 0 ] 2>/dev/null || { echo '{"ok":false,"error":"format12 group 数为零"}'; return 1; }
        j=0; cap=$ng; [ "$cap" -gt 60000 ] 2>/dev/null && cap=60000
        while [ "$j" -lt "$cap" ]; do
            gp=$((f12off + 16 + j * 12))
            gs=$(u32 "$F" "$gp" 2>/dev/null || echo 0)
            ge=$(u32 "$F" $((gp + 4)) 2>/dev/null || echo 0)
            # 单个 group 与本组范围求交
            v=$(_ovl "$gs" "$ge" 32 591); c1=$((c1 + v))
            v=$(_ovl "$gs" "$ge" 880 1023); c2=$((c2 + v))
            v=$(_ovl "$gs" "$ge" 1024 1279); c3=$((c3 + v))
            v=$(_ovl "$gs" "$ge" 1424 1535); c4=$((c4 + v))
            v=$(_ovl "$gs" "$ge" 1536 1791); c5=$((c5 + v))
            v=$(_ovl "$gs" "$ge" 8192 11263); c6=$((c6 + v))
            v=$(_ovl "$gs" "$ge" 12352 12543); c7=$((c7 + v))
            v=$(_ovl "$gs" "$ge" 19968 40959); c8=$((c8 + v))
            v=$(_ovl "$gs" "$ge" 44032 55215); c9=$((c9 + v))
            v=$(_ovl "$gs" "$ge" 127744 129791); c10=$((c10 + v))
            j=$((j + 1))
        done
        fmt=12; cnt=$ng
    elif [ "$f4off" != "0" ]; then
        segx2=$(u16 "$F" $((f4off + 6)) 2>/dev/null || echo 0)
        segs=$((segx2 / 2))
        [ "$segs" -gt 0 ] 2>/dev/null || { echo '{"ok":false,"error":"format4 段数为零"}'; return 1; }
        j=0
        while [ "$j" -lt "$segs" ]; do
            eoff=$((f4off + 14 + j * 2))
            endc=$(u16 "$F" "$eoff" 2>/dev/null || echo 0)
            soff=$((f4off + 16 + segs * 2 + j * 2))
            startc=$(u16 "$F" "$soff" 2>/dev/null || echo 0)
            v=$(_ovl "$startc" "$endc" 32 591); c1=$((c1 + v))
            v=$(_ovl "$startc" "$endc" 880 1023); c2=$((c2 + v))
            v=$(_ovl "$startc" "$endc" 1024 1279); c3=$((c3 + v))
            v=$(_ovl "$startc" "$endc" 1424 1535); c4=$((c4 + v))
            v=$(_ovl "$startc" "$endc" 1536 1791); c5=$((c5 + v))
            v=$(_ovl "$startc" "$endc" 8192 11263); c6=$((c6 + v))
            v=$(_ovl "$startc" "$endc" 12352 12543); c7=$((c7 + v))
            v=$(_ovl "$startc" "$endc" 19968 40959); c8=$((c8 + v))
            v=$(_ovl "$startc" "$endc" 44032 55215); c9=$((c9 + v))
            v=$(_ovl "$startc" "$endc" 127744 129791); c10=$((c10 + v))
            j=$((j + 1))
        done
        fmt=4; cnt=$segs
    else
        echo '{"ok":false,"error":"没有可用的 cmap 子表（format 4/12）"}'
        return 1
    fi

    pct() { tot=$(( $2 - $1 + 1 )); [ "$tot" -gt 0 ] 2>/dev/null && echo $(( $3 * 100 / tot )) || echo 0; }
    printf '{"ok":true,"cmapFormat":%d,"entries":%d,"ranges":{"latin":%d,"greek":%d,"cyrillic":%d,"hebrew":%d,"arabic":%d,"symbols":%d,"kana":%d,"cjk":%d,"hangul":%d,"emoji":%d}}\n' \
        "$fmt" "$cnt" \
        "$(pct 32 591 $c1)" "$(pct 880 1023 $c2)" "$(pct 1024 1279 $c3)" \
        "$(pct 1424 1535 $c4)" "$(pct 1536 1791 $c5)" "$(pct 8192 11263 $c6)" \
        "$(pct 12352 12543 $c7)" "$(pct 19968 40959 $c8)" "$(pct 44032 55215 $c9)" \
        "$(pct 127744 129791 $c10)"
}

# 区间相交长度
_ovl() {
    s=$1; e=$2; rs=$3; re=$4
    [ "$e" -lt "$rs" ] 2>/dev/null && { echo 0; return; }
    [ "$s" -gt "$re" ] 2>/dev/null && { echo 0; return; }
    a=$(( s > rs ? s : rs ))
    b=$(( e < re ? e : re ))
    echo $(( b - a + 1 ))
}

_coverage() {
    # TTC 的 cmap 在第一个面的表目录里，不能用绝对 0
    base=$(_face_offset 0 2>/dev/null || echo 0)
    [ -n "$base" ] || base=0
    r=$(find_table "$F" "cmap" "$base" 2>/dev/null) || { echo '{"ok":false,"error":"无 cmap 表"}'; return 1; }
    set -- $r
    coff=$1
    n=$(u16 "$F" $((coff + 2)) 2>/dev/null || echo 0)
    [ "$n" -gt 0 ] 2>/dev/null || { echo '{"ok":false,"error":"cmap 子表数为零"}'; return 1; }

    # 找 format 12 子表（platform 0/3, encoding 10）
    fmt12=0; f12off=0
    fmt4=0;  f4off=0
    i=0
    while [ "$i" -lt "$n" ]; do
        rec=$((coff + 4 + i * 8))
        pid=$(u16 "$F" "$rec" 2>/dev/null || echo 0)
        eid=$(u16 "$F" $((rec + 2)) 2>/dev/null || echo 0)
        so=$(u32 "$F" $((rec + 4)) 2>/dev/null || echo 0)
        [ "$so" -gt 0 ] 2>/dev/null || { i=$((i + 1)); continue; }
        ftype=$(u16 "$F" $((coff + so)) 2>/dev/null || echo 0)
        case "$ftype" in
            12) [ "$fmt12" = "0" ] && { fmt12=1; f12off=$((coff + so)); } ;;
            4)  [ "$fmt4" = "0" ] && { fmt4=1; f4off=$((coff + so)); } ;;
        esac
        i=$((i + 1))
    done

    # 各 script 范围（start end label）
    RANGES="0x0020:0x024F:latin
0x0370:0x03FF:greek
0x0400:0x04FF:cyrillic
0x0590:0x05FF:hebrew
0x0600:0x06FF:arabic
0x2000:0x2BFF:symbols
0x3040:0x30FF:kana
0x4E00:0x9FFF:cjk
0xAC00:0xD7AF:hangul
0x1F300:0x1FAFF:emoji"

    if [ "$fmt12" = "1" ]; then
        ng=$(u32 "$F" $((f12off + 12)) 2>/dev/null || echo 0)
        [ "$ng" -gt 0 ] 2>/dev/null || { echo '{"ok":false,"error":"format12 group 数为零"}'; return 1; }
        out=""; first=1
        for R in $RANGES; do
            rs=${R%%:*}; rest=${R#*:}; re=${rest%%:*}; rl=${rest#*:}
            rs=$((rs)); re=$((re))
            hit=0
            j=0
            # 最多扫 20000 组，防超大 cmap 卡死
            while [ "$j" -lt "$ng" ] && [ "$j" -lt 20000 ]; do
                gp=$((f12off + 16 + j * 12))
                gs=$(u32 "$F" "$gp" 2>/dev/null || echo 0)
                ge=$(u32 "$F" $((gp + 4)) 2>/dev/null || echo 0)
                [ "$gs" -gt "$re" ] 2>/dev/null && break
                if [ "$ge" -ge "$rs" ] 2>/dev/null && [ "$gs" -le "$re" ] 2>/dev/null; then
                    a=$(( gs > rs ? gs : rs ))
                    b=$(( ge < re ? ge : re ))
                    hit=$((hit + b - a + 1))
                fi
                j=$((j + 1))
            done
            total=$((re - rs + 1))
            pct=0
            [ "$total" -gt 0 ] 2>/dev/null && pct=$((hit * 100 / total))
            [ "$first" = "1" ] && first=0 || out="$out,"
            out="$out\"$rl\":$pct"
        done
        printf '{"ok":true,"cmapFormat":12,"groups":%d,"ranges":{%s}}\n' "$ng" "$out"
    elif [ "$fmt4" = "1" ]; then
        segx2=$(u16 "$F" $((f4off + 6)) 2>/dev/null || echo 0)
        segs=$((segx2 / 2))
        [ "$segs" -gt 0 ] 2>/dev/null || { echo '{"ok":false,"error":"format4 段数为零"}'; return 1; }
        out=""; first=1
        for R in $RANGES; do
            rs=${R%%:*}; rest=${R#*:}; re=${rest%%:*}; rl=${rest#*:}
            rs=$((rs)); re=$((re))
            hit=0
            j=0
            while [ "$j" -lt "$segs" ]; do
                eoff=$((f4off + 14 + j * 2))
                endc=$(u16 "$F" "$eoff" 2>/dev/null || echo 0)
                soff=$((f4off + 16 + segs * 2 + j * 2))
                startc=$(u16 "$F" "$soff" 2>/dev/null || echo 0)
                [ "$startc" -gt "$re" ] 2>/dev/null && break
                if [ "$endc" -ge "$rs" ] 2>/dev/null && [ "$startc" -le "$re" ] 2>/dev/null; then
                    a=$(( startc > rs ? startc : rs ))
                    b=$(( endc < re ? endc : re ))
                    hit=$((hit + b - a + 1))
                fi
                j=$((j + 1))
            done
            total=$((re - rs + 1))
            pct=0
            [ "$total" -gt 0 ] 2>/dev/null && pct=$((hit * 100 / total))
            [ "$first" = "1" ] && first=0 || out="$out,"
            out="$out\"$rl\":$pct"
        done
        printf '{"ok":true,"cmapFormat":4,"segments":%d,"ranges":{%s}}\n' "$segs" "$out"
    else
        echo '{"ok":false,"error":"没有可用的 cmap 子表（format 4/12）"}'
        return 1
    fi
}

_coverage() {
    # 只用字形数量级判断（name 表扫描在 230 个槽位上太慢，实测拖到分钟级）。
    # CJK 字体字形通常 > 8000，纯拉丁常在 500~3000。
    G=$(glyph_count "$F" "$(_face_offset 0)" 2>/dev/null || echo 0)
    if [ "$G" -ge 8000 ] 2>/dev/null; then
        echo "cjk"
    elif [ "$G" -ge 500 ] 2>/dev/null; then
        echo "latin"
    else
        echo "unknown"
    fi
}

# Unicode 精确覆盖：只统计 cmap 中真正映射到非 0 glyph 的码位。
# 与 unicode 的区间统计不同，缺字字体会在这里暴露（声明区间不等于有字形）。
_uro_coverage() {
    base=$(_face_offset 0 2>/dev/null || echo 0)
    [ -n "$base" ] || base=0
    r=$(find_table "$F" "cmap" "$base" 2>/dev/null) || { echo '{"ok":false,"error":"无 cmap 表"}'; return 1; }
    set -- $r
    coff=$1; clen=$2
    [ -n "$clen" ] && [ "$clen" -gt 16 ] 2>/dev/null || { echo '{"ok":false,"error":"cmap 表长度异常"}'; return 1; }
    TMPROOT="$MODDIR/tmp"
    mkdir -p "$TMPROOT" 2>/dev/null || { echo '{"ok":false,"error":"无法创建字体解析临时目录"}'; return 1; }
    chmod 0700 "$TMPROOT" 2>/dev/null
    TMP="$TMPROOT/omnifont_uro.$$"
    dd if="$F" bs=1 skip="$coff" count="$clen" 2>/dev/null | od -An -tu1 -v > "$TMP" 2>/dev/null
    awk '
    BEGIN {
        split("12289 12290 65292 65281 65311 12298 12299 8216 8217 8220 8221 12304 12305 65307 65306 65288 65289 8212 8230 183", P, " ")
        nP = 20
        uro = 0; lat = 0; pun = 0; work = 0
    }
    { for (i = 1; i <= NF; i++) b[n++] = $i + 0 }
    function u16(p) { return b[p] * 256 + b[p+1] }
    function u32(p) { return ((b[p] * 256 + b[p+1]) * 256 + b[p+2]) * 256 + b[p+3] }
    function lo(a, c) { return (a > c) ? a : c }
    function hi(a, c) { return (a < c) ? a : c }
    # 连续区间 [gs,ge] 映射到 gid = base + (c - gs)；zero 为 gid==0 的码位（无则 -1）。
    # 参数里多写的是局部变量，避免污染外层循环变量。
    function addContig(gs, ge, base, zero,   a, z, cnt, k, c, g) {
        a = lo(gs, 19968); z = hi(ge, 40959)
        if (z >= a) {
            cnt = z - a + 1
            if (zero >= a && zero <= z) cnt--
            uro += cnt
        }
        a = lo(gs, 32); z = hi(ge, 126)
        if (z >= a) {
            cnt = z - a + 1
            if (zero >= a && zero <= z) cnt--
            lat += cnt
        }
        for (k = 1; k <= nP; k++) {
            c = P[k] + 0
            if (c < gs || c > ge || c == zero) continue
            g = base + (c - gs)
            if (g != 0) pun++
        }
    }
    END {
        if (n < 16) { print "{\"ok\":false,\"error\":\"cmap 数据不足\"}"; exit 1 }
        ntab = b[2] * 256 + b[3]
        off4 = -1; off12 = -1
        for (t = 0; t < ntab; t++) {
            sp = 4 + t * 8
            if (sp + 7 >= n) break
            so = u32(sp + 4)
            if (so + 3 >= n) continue
            f = u16(so)
            if (f == 12 && off12 < 0) off12 = so
            if (f == 4 && off4 < 0) off4 = so
        }
        if (off12 >= 0) {
            ng = u32(off12 + 12)
            for (g = 0; g < ng; g++) {
                gp = off12 + 16 + g * 12
                if (gp + 11 >= n) break
                gs = u32(gp); ge = u32(gp + 4); sg = u32(gp + 8)
                if (ge < gs) continue
                addContig(gs, ge, sg, (sg == 0) ? gs : -1)
            }
            fmt = 12
        } else if (off4 >= 0) {
            segx2 = u16(off4 + 6)
            segs = int(segx2 / 2)
            for (i = 0; i < segs; i++) {
                ep = off4 + 14 + i * 2
                sp2 = off4 + 16 + segs * 2 + i * 2
                if (ep + 1 >= n || sp2 + 1 >= n) break
                ec = u16(ep); sc = u16(sp2)
                if (sc > ec) continue
                dp = off4 + 16 + 4 * segs + i * 2
                rp = off4 + 16 + 6 * segs + i * 2
                if (dp + 1 >= n || rp + 1 >= n) break
                d = u16(dp); ro = u16(rp)
                if (ro == 0) {
                    zc = (d % 65536 == 0) ? -1 : (65536 - (d % 65536))
                    addContig(sc, ec, 1, zc); continue
                }
                a = lo(sc, 19968); z = hi(ec, 40959)
                if (z >= a) {
                    work += z - a + 1
                    if (work > 400000) { print "{\"ok\":false,\"error\":\"cmap 结构过于复杂\"}"; exit 1 }
                    for (c = a; c <= z; c++) {
                        q = rp + ro + 2 * (c - sc)
                        if (q + 1 >= n) continue
                        gid = b[q] * 256 + b[q+1]
                        if (gid != 0) { gid = (gid + d) % 65536; if (gid != 0) uro++ }
                    }
                }
                a = lo(sc, 32); z = hi(ec, 126)
                if (z >= a) {
                    for (c = a; c <= z; c++) {
                        q = rp + ro + 2 * (c - sc)
                        if (q + 1 >= n) continue
                        gid = b[q] * 256 + b[q+1]
                        if (gid != 0) { gid = (gid + d) % 65536; if (gid != 0) lat++ }
                    }
                }
                for (k = 1; k <= nP; k++) {
                    c = P[k] + 0
                    if (c < sc || c > ec) continue
                    q = rp + ro + 2 * (c - sc)
                    if (q + 1 >= n) continue
                    gid = b[q] * 256 + b[q+1]
                    if (gid != 0) { gid = (gid + d) % 65536; if (gid != 0) pun++ }
                }
            }
            fmt = 4
        } else {
            print "{\"ok\":false,\"error\":\"没有可用的 cmap 子表（format 4/12）\"}"
            exit 1
        }
        printf "{\"ok\":true,\"cmapFormat\":%d,\"uro\":{\"mapped\":%d,\"total\":20992},\"latin\":{\"mapped\":%d,\"total\":95},\"punct\":{\"mapped\":%d,\"total\":20}}\n", fmt, uro, lat, pun
    }
    ' "$TMP" 2>/dev/null
    RC=$?
    rm -f "$TMP" 2>/dev/null
    return $RC
}

case "$1" in
    info)
        BASE=$(_face_offset 0)
        printf '{"ok":true,"file":"%s","format":"%s","size":%s,"tables":%s,"weight":%s,"glyphs":%s,"variable":%s,"faces":%s,"name":"%s","coverage":"%s","cmapOk":%s}\n' \
            "$(printf '%s' "$F" | sed 's/\\/\\\\/g; s/"/\\"/g')" \
            "$(_fmt)" "$(_size)" "$(num_tables "$F" "$BASE")" \
            "$(font_weight "$F" "$BASE" 2>/dev/null || echo 400)" \
            "$(glyph_count "$F" "$BASE" 2>/dev/null || echo 0)" \
            "$(is_variable "$F" "$BASE" >/dev/null 2>&1 && echo 1 || echo 0)" \
            "$(_faces)" \
            "$(name_field "$F" 1 "$BASE" 2>/dev/null | sed 's/\\/\\\\/g; s/"/\\"/g')" \
            "$(_coverage)" "$(_cmap_ok)"
        ;;
    weight)    font_weight "$F" "$(_face_offset 0)" 2>/dev/null || echo 400 ;;
    glyphs)    glyph_count "$F" "$(_face_offset 0)" 2>/dev/null || echo 0 ;;
    variable)  is_variable "$F" "$(_face_offset 0)" >/dev/null 2>&1 && echo 1 || echo 0 ;;
    ttc-faces) _faces ;;
    validate)  _validate ;;
    coverage)  _coverage ;;
    uro)       _uro_coverage ;;
    cmap)      _cmap_ok ;;
    unicode)   _unicode_coverage ;;
    faces)     _faces_report ;;
    format)    _fmt ;;
    *)
        echo "用法: font/engine.sh info|weight|glyphs|variable|faces|validate|coverage|uro|cmap|format <file>"
        ;;
esac
