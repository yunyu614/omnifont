#!/system/bin/sh
# OmniFont - 状态查询（JSON）
#
# 数据来源全部走 engine/，不再自己判断挂载状态。

MODDIR=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
[ -n "$MODDIR" ] || MODDIR=$(pwd)
export MODDIR
CONFDIR="$MODDIR/config"
FONTS="$MODDIR/fonts"

esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
jstr() { printf '"%s"' "$(esc "$1")"; }

rc() {
    f="$CONFDIR/$1"
    [ -f "$f" ] && cat "$f" 2>/dev/null | tr -d '\r\n ' || echo ""
}

CUR=$(rc current); CJKF=$(rc cjk); LATF=$(rc latin)
LEVEL=$(rc level); [ -n "$LEVEL" ] || LEVEL=core
PREV=$(rc previous)

# 环境
ENVJSON=$(sh "$MODDIR/engine/detector.sh" json 2>/dev/null)
ADAPTJSON=$(sh "$MODDIR/engine/adapter.sh" json 2>/dev/null)
MGR=$(printf '%s' "$ENVJSON" | sed -n 's/.*"manager":"\([^"]*\)".*/\1/p')
ROM=$(printf '%s' "$ADAPTJSON" | sed -n 's/.*"rom":"\([^"]*\)".*/\1/p')
STRAT=$(printf '%s' "$ADAPTJSON" | sed -n 's/.*"strategy":"\([^"]*\)".*/\1/p')

# 生效判定
MOUNTED=false
NGEN=$(ls "$MODDIR/system/fonts" 2>/dev/null | grep -cE '\.(ttf|otf|ttc)$')
if [ "${NGEN:-0}" -gt 0 ]; then
    MOUNTED=true
elif [ -f /data/system/theme/fonts/Roboto-Regular.ttf ] && [ -L /data/system/fonts/theme_webview/Roboto-Regular.ttf ]; then
    T=$(readlink /data/system/fonts/theme_webview/Roboto-Regular.ttf 2>/dev/null)
    [ "$T" = "/data/system/theme/fonts/Roboto-Regular.ttf" ] && MOUNTED=true
fi

# 开机保护状态
PROTECT=false; PHASE=""
if [ -f "$CONFDIR/boot-state" ]; then
    PHASE=$(sed -n 's/^phase=//p' "$CONFDIR/boot-state" 2>/dev/null)
    [ "$PHASE" = "booting" ] || [ "$PHASE" = "mounted" ] && PROTECT=true
fi

APPLIED=false
[ -n "$CUR$CJKF$LATF" ] && APPLIED=true
DISABLED=false
[ -f "$CONFDIR/current.disabled" ] && DISABLED=true

# 槽位统计：用 scanner（带缓存，0.01s）；保护数从 config 缓存读，避免每次全量 classify
SCAN=$(sh "$MODDIR/engine/scanner.sh" 2>/dev/null)
SLOT_TOTAL=$(printf '%s' "$SCAN" | grep -o '"name"' | wc -l | tr -d ' ')
SLOT_PROTECTED=""
[ -f "$CONFDIR/slot-protected" ] && SLOT_PROTECTED=$(cat "$CONFDIR/slot-protected" 2>/dev/null)
[ -n "$SLOT_PROTECTED" ] || SLOT_PROTECTED=0

# 字体库（JSON 数组）
FONTS_JSON=""
_n=$(cd "$FONTS" 2>/dev/null && ls -S *.ttf *.otf *.ttc 2>/dev/null | wc -l | tr -d ' ')
if [ "${_n:-0}" -gt 0 ]; then
    FONTS_JSON=$(cd "$FONTS" 2>/dev/null && ls -S *.ttf *.otf *.ttc 2>/dev/null | while IFS= read -r f; do
        [ -n "$f" ] && printf '%s"%s"' "$( [ -n "$_sep" ] && printf ',' )" "$(printf '%s' "$f" | sed 's/\\/\\\\/g; s/"/\\"/g')"
        _sep=1
    done)
fi

printf '{"ok":true,"module":"v2.1.0","manager":%s,"rom":%s,"strategy":%s,"current":%s,"cjk":%s,"latin":%s,"level":%s,"previous":%s,"applied":%s,"mounted":%s,"protect":%s,"phase":%s,"autoDisabled":%s,"slots":%s,"slotTotal":%s,"slotProtected":%s,"fonts":[%s]}\n' \
    "$(jstr "$MGR")" "$(jstr "$ROM")" "$(jstr "$STRAT")" \
    "$(jstr "$CUR")" "$(jstr "$CJKF")" "$(jstr "$LATF")" "$(jstr "$LEVEL")" "$(jstr "$PREV")" \
    "$APPLIED" "$MOUNTED" "$PROTECT" "$(jstr "$PHASE")" "$DISABLED" \
    "$SLOT_TOTAL" "$SLOT_TOTAL" "$SLOT_PROTECTED" \
    "$FONTS_JSON"
exit 0
