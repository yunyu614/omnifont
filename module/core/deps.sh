#!/system/bin/sh
# OmniFont Core - 依赖检测
#
# 用法：sh core/deps.sh check|missing|json
#
# 原则：缺失工具时降级而不是崩溃，但必须能说清「缺什么、影响什么」。

# 必需（缺失则核心功能不可用）
REQUIRED="sh awk sed grep cat cp mv rm mkdir ls stat readlink md5sum xxd od dd iconv"
# 推荐（缺失则部分功能降级）
RECOMMENDED="sha256sum unzip zip mktemp dmesg getprop od tr cut head tail sort wc"
# 可选（缺失只影响特定功能）
OPTIONAL="python3"

_has() { command -v "$1" >/dev/null 2>&1; }

_check_list() {
    miss=""
    for c in $1; do
        _has "$c" || miss="$miss $c"
    done
    echo "$miss" | sed 's/^ *//'
}

_missing_required() { _check_list "$REQUIRED"; }
_missing_recommended() { _check_list "$RECOMMENDED"; }
_missing_optional() { _check_list "$OPTIONAL"; }

case "$1" in
    check)
        R=$(_missing_required)
        M=$(_missing_recommended)
        [ -z "$R" ] && [ -z "$M" ] && echo "ok" || { echo "missing:${R:+ required=[$R]}${M:+ recommended=[$M]}"; }
        ;;
    missing)
        _missing_required
        ;;
    json)
        R=$(_missing_required); M=$(_missing_recommended); O=$(_missing_optional)
        printf '{"ok":%s,"required":"%s","recommended":"%s","optional":"%s"}\n' \
            "$([ -z "$R" ] && echo true || echo false)" \
            "$(printf '%s' "$R" | sed 's/"/\\"/g')" \
            "$(printf '%s' "$M" | sed 's/"/\\"/g')" \
            "$(printf '%s' "$O" | sed 's/"/\\"/g')"
        ;;
    *)
        echo "用法: deps.sh check|missing|json"
        ;;
esac
