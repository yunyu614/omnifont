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

# 配置状态必须先初始化：后面的 theme / mount 判断会使用 APPLIED。
APPLIED=false
[ -n "$CUR$CJKF$LATF" ] && APPLIED=true

# ---- 挂载状态分级（不能把"软链存在"当成"已生效"）----
# linkGenerated  模块内已生成挂载结构
# mapped         系统路径确实有对应映射（magic mount / 主题链指向我们）
# visible        系统进程能看到（此处只做弱判断，无法可靠验证）
NGEN=$(ls "$MODDIR/system/fonts" 2>/dev/null | grep -cE '\.(ttf|otf|ttc)$')
LINK_GEN=false
[ "${NGEN:-0}" -gt 0 ] && LINK_GEN=true

MAPPED=false
# 关键：不能只看 /proc/mounts 有没有 /system/fonts —— 每台 Android 都有这个挂载点。
# 必须证明系统路径下的文件内容确实与模块目标一致，不能只比文件名或大小。
if [ "$LINK_GEN" = "true" ]; then
    for f in "$MODDIR/system/fonts"/*.ttf "$MODDIR/system/fonts"/*.otf "$MODDIR/system/fonts"/*.ttc; do
        [ -e "$f" ] || [ -L "$f" ] || continue
        base=$(basename "$f" 2>/dev/null)
        [ -n "$base" ] || continue
        sys="/system/fonts/$base"
        [ -f "$sys" ] || continue
        src="$f"
        [ -L "$src" ] && src=$(readlink -f "$src" 2>/dev/null)
        [ -n "$src" ] && [ -f "$src" ] || continue
        # 真正验证系统当前可见文件与模块目标内容一致；仅比较大小会误判同尺寸字体。
        if cmp -s "$src" "$sys" 2>/dev/null; then
            MAPPED=true
            break
        fi
    done
fi

# HyperOS 主题链：必须是 theme/fonts 下真实存在的文件
# 只有本模块写过 theme 目标（applied 或存在备份）时才认 theme 链。
# 系统自带的 /data/system/fonts/theme_webview/Roboto-Regular.ttf 一直存在，
# 把它当成「本模块已映射」会在没配置时谎报 mounted/verified。
if [ "$MAPPED" = "false" ] && [ "$APPLIED" = "true" ] && [ -L /data/system/fonts/theme_webview/Roboto-Regular.ttf ]; then
    T=$(readlink /data/system/fonts/theme_webview/Roboto-Regular.ttf 2>/dev/null)
    case "$T" in
        /data/system/theme/fonts/*) [ -s "$T" ] && MAPPED=true ;;
    esac
fi
# 【真机验证发现】无配置、无链接、无事务记录时，本模块什么都没做，
# 四个状态必须是 false。否则面板会在空状态下显示「已挂载已验证」。
if [ "$APPLIED" != "true" ] && [ "$LINK_GEN" != "true" ] && [ ! -f "$CONFDIR/mount-txn" ]; then
    MAPPED=false
fi

MOUNTED=$MAPPED

# visible：SystemUI 进程是否能看到目标（弱判断，无法做系统级证明）
VISIBLE=false
if [ "$MAPPED" = "true" ]; then
    VISIBLE=true   # 内容一致 + 目标路径可读，作为弱证据
fi

# verified：完整验证通过 = 有事务记录 + backend verify 成功
VERIFIED=false
# 只有本模块实际动过（有配置应用 / 有生成链接 / 有事务记录）才做验证。
# 否则系统自带的 theme 目标会被误算成「本模块已验证」。
if [ "$APPLIED" = "true" ] || [ "$LINK_GEN" = "true" ] || [ -f "$CONFDIR/mount-txn" ]; then
if [ -f "$CONFDIR/mount-txn" ]; then
    RV=$(sh "$MODDIR/mount/backend/magic_mount.sh" verify 2>/dev/null)
    case "$RV" in *'"ok":true'*) VERIFIED=true ;; esac
elif [ -s /data/system/theme/fonts/Roboto-Regular.ttf ]; then
    RV=$(sh "$MODDIR/mount/backend/theme_copy.sh" verify 2>/dev/null)
    case "$RV" in *'"ok":true'*) VERIFIED=true ;; esac
fi
fi
# HyperOS manual 真文件覆盖没有 mount-txn：以系统可见文件与模块文件逐字节一致作为验证依据。
if [ -f "$CONFDIR/manual" ] && [ "$MAPPED" = "true" ]; then
    VERIFIED=true
fi

# 开机保护状态
PROTECT=false; PHASE=""
if [ -f "$CONFDIR/boot-state" ]; then
    PHASE=$(sed -n 's/^phase=//p' "$CONFDIR/boot-state" 2>/dev/null)
    if [ "$PHASE" = "booting" ] || [ "$PHASE" = "mounted" ]; then PROTECT=true; fi
fi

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

VER=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -1)
[ -n "$VER" ] || VER="unknown"
printf '{"ok":true,"module":"%s","manager":%s,"rom":%s,"strategy":%s,"current":%s,"cjk":%s,"latin":%s,"level":%s,"previous":%s,"applied":%s,"linkGenerated":%s,"mapped":%s,"visible":%s,"mounted":%s,"verified":%s,"protect":%s,"phase":%s,"autoDisabled":%s,"slots":%s,"slotTotal":%s,"slotProtected":%s,"fonts":[%s]}\n' \
    "$VER" "$(jstr "$MGR")" "$(jstr "$ROM")" "$(jstr "$STRAT")" \
    "$(jstr "$CUR")" "$(jstr "$CJKF")" "$(jstr "$LATF")" "$(jstr "$LEVEL")" "$(jstr "$PREV")" \
    "$APPLIED" "$LINK_GEN" "$MAPPED" "$VISIBLE" "$MOUNTED" "$VERIFIED" "$PROTECT" "$(jstr "$PHASE")" "$DISABLED" \
    "$SLOT_TOTAL" "$SLOT_TOTAL" "$SLOT_PROTECTED" \
    "$FONTS_JSON"
exit 0
