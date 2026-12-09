#!/system/bin/sh
# OmniFont - 状态查询（JSON）
#
# 生效判定：拿模块里生成的软链，和 /system/fonts 对应路径比内容。
#   相等 → magic mount 已经生效（本次开机已换字体）
#   不等 → 配置好了但还没重启，或管理器没接管
#
# 性能：只做一次 ls + 少量 stat，不逐项 md5。

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
. "$MODDIR/bin/paths.sh" 2>/dev/null || exit 1

esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/\\t/g'; }
jstr() { printf '"%s"' "$(esc "$1")"; }

read_conf() {
    f="$CONFDIR/$1"
    [ -f "$f" ] && cat "$f" 2>/dev/null | tr -d '\r\n ' || echo ""
}

CUR=$(read_conf current)
CJKF=$(read_conf cjk)
LATF=$(read_conf latin)
LEVEL=$(read_conf level)
[ -n "$LEVEL" ] || LEVEL=core
PREV=$(read_conf previous)

HIST=""
[ -f "$CONFDIR/history" ] && HIST=$(cat "$CONFDIR/history" 2>/dev/null | tr '\n' '|' | sed 's/|$//')

# ---------- 字体库（一次 stat）----------
SIZES=$(cd "$FONTS" 2>/dev/null && stat -c '%s %n' *.ttf *.otf *.ttc 2>/dev/null | awk '!seen[$2]++')

# ---------- 预览软链（序号命名，零额外进程）----------
PREVDIR="$MODDIR/webroot/preview"
mkdir -p "$PREVDIR" 2>/dev/null
rm -f "$PREVDIR"/* 2>/dev/null

# ---------- 生效判定（复制到 theme 目录 + webview 链）----------
GEN=0
[ -f "$THEME_FONTS/Roboto-Regular.ttf" ] && GEN=1

MOUNTED=false
if [ -L "$WEBVIEW_TARGET" ]; then
    TGT=$(readlink "$WEBVIEW_TARGET" 2>/dev/null)
    [ "$TGT" = "$THEME_FONTS/Roboto-Regular.ttf" ] && [ -f "$THEME_FONTS/Roboto-Regular.ttf" ] && MOUNTED=true
fi

APPLIED=false
[ -n "$CUR" ]  && [ -f "$FONTS/$CUR" ]  && APPLIED=true
[ -n "$CJKF" ] && [ -f "$FONTS/$CJKF" ] && APPLIED=true
[ -n "$LATF" ] && [ -f "$FONTS/$LATF" ] && APPLIED=true

PROTECT=false
[ -f "$CONFDIR/booting" ] && PROTECT=true
DISABLED=false
[ -f "$CONFDIR/current.disabled" ] && DISABLED=true

ENVJSON=$(sh "$MODDIR/bin/env.sh" json 2>/dev/null)
[ -z "$ENVJSON" ] && ENVJSON='{"manager":"Unknown","metamodule":false}'
ENVBODY=$(printf '%s' "$ENVJSON" | sed 's/^{//; s/}$//')

# ---------- 输出 ----------
printf '{"ok":true,"module":%s,"current":%s,"cjk":%s,"latin":%s,"split":%s,"previous":%s,"history":%s,"applied":%s,"mounted":%s,"level":%s,"slots":%s,"protect":%s,"autoDisabled":%s,%s,"fonts":[' \
    "$(jstr "$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -1)")" \
    "$(jstr "$CUR")" "$(jstr "$CJKF")" "$(jstr "$LATF")" \
    "$([ -n "$CJKF$LATF" ] && echo true || echo false)" \
    "$(jstr "$PREV")" "$(jstr "$HIST")" \
    "$APPLIED" "$MOUNTED" "$(jstr "$LEVEL")" "$GEN" "$PROTECT" "$DISABLED" "$ENVBODY"

FIRST=1
IDX=0
while IFS=' ' read -r sz n; do
    [ -z "$n" ] && continue
    [ -f "$FONTS/$n" ] || continue

    [ "$n" = "$CUR" ] && a=true || a=false

    ext="${n##*.}"
    pv=""
    ln -sf "../../fonts/$n" "$PREVDIR/p$IDX.$ext" 2>/dev/null && pv="p$IDX.$ext"

    [ $FIRST -eq 1 ] || printf ','
    printf '{"name":%s,"size":%s,"active":%s,"pv":%s}' "$(jstr "$n")" "${sz:-0}" "$a" "$(jstr "$pv")"
    FIRST=0
    IDX=$((IDX + 1))
done <<EOF
$SIZES
EOF

printf ']}\n'
exit 0
