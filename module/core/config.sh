#!/system/bin/sh
# OmniFont Core - 配置读写（原子提交）
#
# 用法：
#   sh core/config.sh get <key>
#   sh core/config.sh set <key> <value>
#   sh core/config.sh del <key>
#   sh core/config.sh list
#   sh core/config.sh json
#
# 约定：每个 key 一个文件（config/<key>），写入走「临时文件 → 校验 → rename」。
# 为什么不合并成一个文件：单 key 写入互不影响，并发安全，崩溃时最多丢一个 key。

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}
CONFDIR="$MODDIR/config"

# 允许的 key（白名单，防止路径穿越）
_allowed() {
    case "$1" in
        current|cjk|latin|level|previous|history|slot_count|from-ttc.ttf|\
        boot-state|boot-ok|font.md5|webview-orig|installed_at|late-failed|applied)
            return 0 ;;
    esac
    return 1
}

_get() {
    f="$CONFDIR/$1"
    [ -f "$f" ] && cat "$f" 2>/dev/null || echo ""
}

_set() {
    k="$1"; v="$2"
    _allowed "$k" || { echo "非法 key: $k" >&2; return 1; }
    mkdir -p "$CONFDIR" 2>/dev/null
    tmp="$CONFDIR/.$k.tmp.$$"
    printf '%s' "$v" > "$tmp" 2>/dev/null || return 1
    # 校验：写入长度必须与内容长度一致
    [ "$(wc -c < "$tmp" 2>/dev/null || echo -1)" = "$(printf '%s' "$v" | wc -c | tr -d ' ')" ] || {
        rm -f "$tmp" 2>/dev/null
        return 1
    }
    mv -f "$tmp" "$CONFDIR/$k" 2>/dev/null || { rm -f "$tmp" 2>/dev/null; return 1; }
    return 0
}

case "$1" in
    get)   _get "$2" ;;
    set)   _set "$2" "$3" && echo "ok" || echo "fail" ;;
    del)   _allowed "$2" && { rm -f "$CONFDIR/$2" 2>/dev/null; echo "ok"; } || echo "fail" ;;
    list)
        for k in current cjk latin level previous history slot_count applied boot-state; do
            v=$(_get "$k")
            [ -n "$v" ] && printf '%s=%s\n' "$k" "$v"
        done
        ;;
    json)
        printf '{'
        first=1
        for k in current cjk latin level previous slot_count applied; do
            v=$(_get "$k")
            [ -n "$v" ] || continue
            [ $first -eq 1 ] || printf ','
            printf '"%s":%s' "$k" "$(printf '%s' "$v" | sed 's/\\/\\\\/g; s/"/\\"/g' | sed 's/^/"/; s/$/"/')"
            first=0
        done
        printf '}\n'
        ;;
    *)
        echo "用法: config.sh get|set|del|list|json"
        ;;
esac
