#!/system/bin/sh
# OmniFont - 统一命令分发
# 用法: sh bin/omni.sh <command> [args...]
#
# 命令：status fonts slots apply restore font-del inspect size
#       ttc-split ttc-pack set-weight update-check update-install
#       hook-status log log-clear

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
FONTS="$MODDIR/fonts"
CONF="$MODDIR/config/current"
LOG="$MODDIR/omnifont.log"

. "$MODDIR/bin/lib-sfnt.sh"

esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/\\t/g'; }
jstr() { printf '"%s"' "$(esc "$1")"; }

CMD="$1"
shift 2>/dev/null

case "$CMD" in

# ---------- 状态 ----------
status)
    sh "$MODDIR/bin/status.sh"
    ;;

# ---------- 字体列表 ----------
fonts)
    printf '{"ok":true,"list":['
    FIRST=1
    CUR=""
    [ -f "$CONF" ] && CUR=$(cat "$CONF" 2>/dev/null | tr -d '\r\n ')
    for f in "$FONTS"/*.ttf "$FONTS"/*.otf "$FONTS"/*.ttc; do
        [ -f "$f" ] || continue
        n=$(basename "$f")
        s=$(stat -c %s "$f" 2>/dev/null || echo 0)
        [ $FIRST -eq 1 ] || printf ','
        if [ "$n" = "$CUR" ]; then a=true; else a=false; fi
        printf '{"name":%s,"size":%s,"active":%s}' "$(jstr "$n")" "$s" "$a"
        FIRST=0
    done
    printf ']}\n'
    ;;

# ---------- 槽位 ----------
slots)
    sh "$MODDIR/bin/slots.sh"
    ;;

# ---------- 应用 / 还原 ----------
apply)    sh "$MODDIR/bin/apply.sh" "$1" ;;
restore)  sh "$MODDIR/bin/restore.sh" ;;

# ---------- 删除字体 ----------
font-del)
    N="$1"
    case "$N" in */*|..*) echo '{"ok":false,"error":"非法文件名"}'; exit 1 ;; esac
    F="$FONTS/$N"
    [ -f "$F" ] || { echo '{"ok":false,"error":"字体不存在"}'; exit 1; }
    rm -f "$F" && echo '{"ok":true}'
    ;;

# ---------- 字体体检 ----------
inspect)
    N="$1"
    case "$N" in
        /*)   F="$N" ;;
        */*)  F="$MODDIR/$N" ;;
        *)    F="$FONTS/$N" ;;
    esac
    [ -f "$F" ] || { echo '{"ok":false,"error":"字体不存在"}'; exit 1; }

    SIZE=$(stat -c %s "$F" 2>/dev/null || echo 0)

    if is_ttc "$F"; then
        # TTC：取第一个字体的信息
        NFD=$(u32 "$F" 8)
        BASE=$(u32 "$F" 12)
    else
        NFD=1
        BASE=0
    fi

    VER=$(dd if="$F" bs=1 skip=$((BASE)) count=4 2>/dev/null | xxd -p | tr -d '\n')
    FAMILY=$(name_field "$F" 1 "$BASE")
    FULL=$(name_field "$F" 4 "$BASE")
    SUB=$(name_field "$F" 2 "$BASE")
    VSTR=$(name_field "$F" 5 "$BASE")
    WT=$(font_weight "$F" "$BASE")
    GL=$(glyph_count "$F" "$BASE")
    VF=$(is_variable "$F" "$BASE")
    TAGS=$(table_tags "$F" "$BASE")
    NT=$(num_tables "$F" "$BASE")

    printf '{"ok":true,"ttc":%s,"fontsInTtc":%s,"sfnt":%s,"family":%s,"fullName":%s,"subFamily":%s,"version":%s,"weight":%s,"glyphs":%s,"variable":%s,"numTables":%s,"size":%s,"tables":[%s]}\n' \
        "$([ "$NFD" -gt 1 ] && echo true || echo false)" "$NFD" "$(jstr "$VER")" \
        "$(jstr "$FAMILY")" "$(jstr "$FULL")" "$(jstr "$SUB")" "$(jstr "$VSTR")" \
        "$(jstr "$WT")" "$(jstr "$GL")" "$([ "$VF" = "1" ] && echo true || echo false)" \
        "$NT" "$SIZE" \
        "$(printf '%s' "$TAGS" | tr ' ' '\n' | grep -v '^$' | sed 's/.*/"&"/' | tr '\n' ',' | sed 's/,$//')"
    ;;

# ---------- 体积分析 ----------
size)
    TOTAL=0
    CNT=0
    BUF=""
    for f in "$FONTS"/*.ttf "$FONTS"/*.otf "$FONTS"/*.ttc; do
        [ -f "$f" ] || continue
        s=$(stat -c %s "$f" 2>/dev/null || echo 0)
        TOTAL=$((TOTAL + s))
        CNT=$((CNT + 1))
        h=$(md5sum "$f" 2>/dev/null | cut -d' ' -f1)
        BUF="$BUF$(printf '%s\t%s\t%s\n' "$s" "$h" "$(basename "$f")")
"
    done

    # 查重
    DUP=$(printf '%s' "$BUF" | awk -F'\t' '{ if ($2 != "") c[$2]++ } END { for (k in c) if (c[k] > 1) d++ ; print d+0 }')

    TXT="字体库共 $CNT 个文件，合计 $((TOTAL / 1024)) KB"
    TXT="$TXT\n重复文件组：$DUP"
    if [ "$DUP" -gt 0 ]; then
        TXT="$TXT\n\n重复明细："
        for h in $(printf '%s' "$BUF" | awk -F'\t' '{ if ($2 != "") c[$2]++ } END { for (k in c) if (c[k] > 1) print k }'); do
            names=$(printf '%s' "$BUF" | awk -F'\t' -v H="$h" '$2 == H { printf "%s (%d KB)  ", $3, $1/1024 }')
            TXT="$TXT\n  $names"
        done
    fi

    printf '{"ok":true,"count":%s,"total":%s,"dupGroups":%s,"text":%s}\n' \
        "$CNT" "$TOTAL" "$DUP" "$(jstr "$(printf '%b' "$TXT")")"
    ;;

# ---------- 字重写入 ----------
set-weight)
    N="$1"; W="$2"
    F="$FONTS/$N"
    [ -f "$F" ] || { echo '{"ok":false,"error":"字体不存在"}'; exit 1; }
    case "$W" in ''|*[!0-9]*) echo '{"ok":false,"error":"字重必须是数字"}'; exit 1 ;; esac
    [ "$W" -ge 100 ] && [ "$W" -le 900 ] || { echo '{"ok":false,"error":"字重范围 100-900"}'; exit 1; }

    OFF=$(font_weight_offset "$F" 0) || { echo '{"ok":false,"error":"没有 OS/2 表"}'; exit 1; }

    # 备份一次
    [ -f "$F.orig" ] || cp -f "$F" "$F.orig" 2>/dev/null

    wr_u16 "$W" "$F" "$OFF"

    NEW=$(font_weight "$F" 0)
    printf '{"ok":true,"weight":%s,"text":%s}\n' "$(jstr "$NEW")" \
        "$(jstr "已写入 usWeightClass = $NEW
原文件备份为 $(basename "$F").orig")"
    ;;

# ---------- TTC ----------
ttc-split) sh "$MODDIR/bin/ttc.sh" split "$1" ;;
ttc-pack)  sh "$MODDIR/bin/ttc.sh" pack "$1" ;;

# ---------- 更新 ----------
update-check)   sh "$MODDIR/bin/update.sh" check ;;
update-install) sh "$MODDIR/bin/update.sh" install ;;

# ---------- Hook 状态 ----------
hook-status)
    TXT=""
    # LSPosed 配置库是否存在本模块
    DB=/data/adb/lspd/config/modules_config.db
    if [ -f "$DB" ]; then
        if strings "$DB" 2>/dev/null | grep -q "omnifont"; then
            TXT="LSPosed 已记录 OmniFont Hook 模块"
        else
            TXT="LSPosed 未记录（未安装 Hook APK 或未启用）"
        fi
    else
        TXT="未检测到 LSPosed 配置库"
    fi
    # Hook APK 是否安装
    PKG=/data/app/*/com.dsh.omnifont.hook-*/base.apk
    if ls $PKG >/dev/null 2>&1; then
        TXT="$TXT
Hook APK：已安装"
    else
        TXT="$TXT
Hook APK：未安装"
    fi
    # 生效日志
    HLOG=$MODDIR/hook.log
    if [ -f "$HLOG" ]; then
        TXT="$TXT
最近注入：$(tail -3 "$HLOG" 2>/dev/null | tr '\n' ' ')"
    fi
    printf '{"ok":true,"text":%s}\n' "$(jstr "$TXT")"
    ;;

# ---------- 日志 ----------
log)
    if [ -f "$LOG" ]; then
        T=$(tail -60 "$LOG" 2>/dev/null)
    else
        T="（暂无日志）"
    fi
    printf '{"ok":true,"text":%s}\n' "$(jstr "$T")"
    ;;

log-clear)
    : > "$LOG" 2>/dev/null
    echo '{"ok":true}'
    ;;

*)
    echo "{\"ok\":false,\"error\":\"未知命令: $CMD\"}"
    exit 1
    ;;
esac
