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
SDK=$(getprop ro.build.version.sdk 2>/dev/null | tr -cd '0-9')
[ -n "$SDK" ] || SDK=0
CAPJSON=$(sh "$MODDIR/engine/adapter.sh" capability 2>/dev/null)
MM_DETECTED=$(printf '%s' "$CAPJSON" | sed -n 's/.*"metamodule_detected":\([0-9]*\).*/\1/p')
MM_TYPE=$(printf '%s' "$CAPJSON" | sed -n 's/.*"metamodule_type":"\([^"]*\)".*/\1/p')
MOUNT_BACKEND=$(printf '%s' "$CAPJSON" | sed -n 's/.*"backend":"\([^"]*\)".*/\1/p')
MOUNT_LEVEL=$(printf '%s' "$CAPJSON" | sed -n 's/.*"support_level":"\([^"]*\)".*/\1/p')
MOUNT_REASON=$(printf '%s' "$CAPJSON" | sed -n 's/.*"reason":"\([^"]*\)".*/\1/p')
case "$MM_TYPE" in
    hybrid_mount) MM_NAME="Hybrid Mount" ;;
    magic_mount) MM_NAME="Magic Mount" ;;
    "") MM_NAME="" ;;
    *) MM_NAME="$MM_TYPE" ;;
esac
if [ "$MM_DETECTED" = 1 ]; then
    MOUNT_LABEL="$MM_NAME（能力已识别）"
elif [ "$MGR" = Magisk ]; then
    MOUNT_LABEL="Magisk 原生挂载"
else
    MOUNT_LABEL="未检测到元模块"
fi
case "$MOUNT_LEVEL" in
    capability_detected) MOUNT_REASON="已识别 $MM_NAME / $MOUNT_BACKEND；挂载可用性尚未经过本机实测。" ;;
    needs_provider) MOUNT_REASON="未检测到已声明的挂载提供方，当前不能确认 systemless 挂载能力。" ;;
    unsupported) MOUNT_REASON="当前管理器或挂载环境未通过能力检查。" ;;
    *) [ -n "$MOUNT_REASON" ] || MOUNT_REASON="挂载方式仅表示能力探测结果，不代表字体已成功挂载。" ;;
esac

# 配置状态必须先初始化：后面的 theme / mount 判断会使用 APPLIED。
APPLIED=false
[ -n "$CUR$CJKF$LATF" ] && APPLIED=true

# ---- 挂载状态分级（不能把"软链存在"当成"已生效"）----
# linkGenerated  模块内已生成挂载结构
# mapped         系统路径确实有对应映射（magic mount / 主题链指向我们）
# visible        系统进程能看到（此处只做弱判断，无法可靠验证）
PARTS="system system_ext product vendor odm my_product my_stock mi_ext"
NGEN=0
for part in $PARTS; do
    d="$MODDIR/$part/fonts"
    for f in "$d"/*.ttf "$d"/*.otf "$d"/*.ttc; do
        [ -e "$f" ] || [ -L "$f" ] || continue
        NGEN=$((NGEN + 1))
    done
done
LINK_GEN=false
[ "$NGEN" -gt 0 ] && LINK_GEN=true

MAPPED=false
NMAP=0
# 跨分区核对模块生成项与系统当前可见文件，不能只检查 /system/fonts。
# 必须所有已生成槽位都在系统路径可见，不能用“命中一个”冒充整套字体生效。
for part in $PARTS; do
    d="$MODDIR/$part/fonts"
    sysdir="/$part/fonts"
    for f in "$d"/*.ttf "$d"/*.otf "$d"/*.ttc; do
        [ -e "$f" ] || [ -L "$f" ] || continue
        base=$(basename "$f" 2>/dev/null)
        [ -n "$base" ] || continue
        sys="$sysdir/$base"
        [ -f "$sys" ] || continue
        src="$f"
        [ -L "$src" ] && src=$(readlink -f "$src" 2>/dev/null)
        [ -n "$src" ] && [ -f "$src" ] || continue
        if cmp -s "$src" "$sys" 2>/dev/null; then
            NMAP=$((NMAP + 1))
        fi
    done
done
[ "$NGEN" -gt 0 ] && [ "$NMAP" -eq "$NGEN" ] && MAPPED=true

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

# mounted 必须同时满足系统可见映射与后端验证；mapped 仅作为弱证据单独展示。
MOUNTED=false
[ "$MAPPED" = "true" ] && [ "$VERIFIED" = "true" ] && MOUNTED=true

# 开机保护状态
PROTECT=false; PHASE=""
if [ -f "$CONFDIR/boot-state" ]; then
    PHASE=$(sed -n 's/^phase=//p' "$CONFDIR/boot-state" 2>/dev/null)
    if [ "$PHASE" = "booting" ] || [ "$PHASE" = "mounted" ]; then PROTECT=true; fi
fi

DISABLED=false
[ -f "$CONFDIR/current.disabled" ] && DISABLED=true

# 槽位统计优先读取已有扫描缓存；首屏状态查询不主动启动全量扫描。
SLOT_TOTAL=$(cat "$CONFDIR/slot-total" 2>/dev/null | tr -cd '0-9')
if [ -z "$SLOT_TOTAL" ] && [ -s "$CONFDIR/scan-cache.json" ]; then
    SLOT_TOTAL=$(grep -o '"name"' "$CONFDIR/scan-cache.json" | wc -l | tr -d ' ')
fi
[ -n "$SLOT_TOTAL" ] || SLOT_TOTAL=0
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
printf '{"ok":true,"module":"%s","manager":%s,"rom":%s,"sdk":%s,"strategy":%s,"metamodule":%s,"metamoduleName":%s,"mountLabel":%s,"mountBackend":%s,"mountSupportLevel":%s,"mountReason":%s,"current":%s,"cjk":%s,"latin":%s,"level":%s,"previous":%s,"applied":%s,"linkGenerated":%s,"mapped":%s,"visible":%s,"mounted":%s,"verified":%s,"protect":%s,"phase":%s,"autoDisabled":%s,"slots":%s,"slotTotal":%s,"slotProtected":%s,"fonts":[%s]}\n' \
    "$VER" "$(jstr "$MGR")" "$(jstr "$ROM")" "$SDK" "$(jstr "$STRAT")" "$(jstr "$MM_DETECTED")" "$(jstr "$MM_NAME")" "$(jstr "$MOUNT_LABEL")" "$(jstr "$MOUNT_BACKEND")" "$(jstr "$MOUNT_LEVEL")" "$(jstr "$MOUNT_REASON")" \
    "$(jstr "$CUR")" "$(jstr "$CJKF")" "$(jstr "$LATF")" "$(jstr "$LEVEL")" "$(jstr "$PREV")" \
    "$APPLIED" "$LINK_GEN" "$MAPPED" "$VISIBLE" "$MOUNTED" "$VERIFIED" "$PROTECT" "$(jstr "$PHASE")" "$DISABLED" \
    "$SLOT_TOTAL" "$SLOT_TOTAL" "$SLOT_PROTECTED" \
    "$FONTS_JSON"
exit 0
