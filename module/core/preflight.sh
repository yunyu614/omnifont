#!/system/bin/sh
# OmniFont apply preflight: validate user selections and runtime prerequisites
# before any mount backend is allowed to mutate state.

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}
CONFDIR="$MODDIR/config"
FONTS="$MODDIR/fonts"

_fail() {
    printf '{"ok":false,"stage":"preflight","code":"%s","message":"%s"}\n' "$1" "$2"
    exit 1
}

_safe_leaf() {
    case "$1" in
        ""|.*|*..*|*/*|*[!A-Za-z0-9._+-]*) return 1 ;;
    esac
    return 0
}

selected=""
for key in current cjk latin; do
    file="$CONFDIR/$key"
    [ -f "$file" ] || continue
    name=$(tr -d '\r\n ' < "$file" 2>/dev/null)
    [ -n "$name" ] || continue
    _safe_leaf "$name" || _fail INVALID_FONT_NAME "字体文件名包含不允许的路径或字符"
    case "$name" in
        *.ttf|*.TTF|*.otf|*.OTF|*.ttc|*.TTC) ;;
        *) _fail UNSUPPORTED_FONT_FORMAT "仅接受 TTF、OTF、TTC 字体文件" ;;
    esac
    src="$FONTS/$name"
    [ -f "$src" ] && [ ! -L "$src" ] || _fail FONT_FILE_MISSING "字体库中缺少普通字体文件"
    size=$(stat -c %s "$src" 2>/dev/null || echo 0)
    case "$size" in ''|*[!0-9]*) _fail FONT_SIZE_UNKNOWN "无法读取字体文件大小" ;; esac
    [ "$size" -gt 0 ] && [ "$size" -le 134217728 ] || _fail FONT_SIZE_INVALID "字体文件为空或超过 128 MiB"

    ext=${name##*.}
    case "$ext" in
        ttc|TTC) check=$(MODDIR="$MODDIR" sh "$MODDIR/font/engine.sh" faces "$src" 2>/dev/null); rc=$? ;;
        *) check=$(MODDIR="$MODDIR" sh "$MODDIR/font/engine.sh" validate "$src" 2>/dev/null); rc=$? ;;
    esac
    [ "$rc" -eq 0 ] || _fail FONT_PARSE_FAILED "字体结构校验未通过，未执行应用"
    case "$check" in *'"ok":true'*) ;; *) _fail FONT_PARSE_FAILED "字体结构校验未通过，未执行应用" ;; esac
    selected="$selected $name"
done

[ -n "$selected" ] || _fail NO_FONT_SELECTED "没有选择可应用的字体"

if [ "${OMNI_PREFLIGHT_SKIP_MANAGER:-0}" != "1" ]; then
    manager=$(sh "$MODDIR/engine/adapter.sh" manager 2>/dev/null)
    case "$manager" in
        Magisk|KernelSU|KernelSU-Next|SukiSU|APatch) ;;
        *) _fail MANAGER_UNSUPPORTED "未识别到受支持的 Root 管理器，拒绝执行挂载" ;;
    esac

    rom=$(sh "$MODDIR/engine/detector.sh" rom 2>/dev/null)
    # HyperOS/MIUI theme-copy writes under /data/system and does not use a
    # system overlay provider. Metamodule is required only for overlay backends.
    case "$rom" in
        HyperOS|MIUI) ;;
        *)
            . "$MODDIR/core/v4/manager-detect.sh" 2>/dev/null
            . "$MODDIR/core/v4/manager-capabilities.sh" 2>/dev/null
            ofv4_detect_manager
            ofv4_detect_manager_capabilities
            case "$OFV4_MANAGER:$manager" in
                magisk:Magisk) ;;
                kernelsu:KernelSU|kernelsu:KernelSU-Next|kernelsu:SukiSU|apatch:APatch)
                    if [ "$OFV4_PROVIDER_VALIDATION" = metadata-confirmed ] &&
                       [ "$OFV4_PROVIDER_DISABLED" = false ] &&
                       [ "$OFV4_PROVIDER_SKIP_MOUNT" = false ] &&
                       [ "$OFV4_PROVIDER_REMOVE_PENDING" = false ]; then
                        :
                    else
                        [ -f "$CONFDIR/standalone-enabled" ] ||
                            _fail MOUNT_PROVIDER_UNAVAILABLE "未检测到有效 metamodule；如需独立挂载，请先显式启用并通过能力检测"
                        standalone=$(sh "$MODDIR/mount/backend/standalone_bind.sh" detect 2>/dev/null)
                        case "$standalone" in
                            *'"available":true'*) ;;
                            *) _fail MOUNT_PROVIDER_UNAVAILABLE "metamodule 不可用，独立挂载能力检测也未通过" ;;
                        esac
                    fi
                    ;;
                *) _fail MANAGER_DETECTION_CONFLICT "两套管理器检测结果不一致，拒绝执行挂载" ;;
            esac
            ;;
    esac
fi

case "$rom" in
    HyperOS|MIUI)
        [ -x "$MODDIR/font/rename.sh" ] || [ -f "$MODDIR/font/rename.sh" ] || _fail THEME_BACKEND_MISSING "主题字体名称改写引擎缺失"
        [ -f "$MODDIR/mount/backend/theme_copy.sh" ] || _fail THEME_BACKEND_MISSING "主题字体后端缺失"
        ;;
esac

plan="$CONFDIR/.preflight-plan.$$"
trap 'rm -f "$plan"' EXIT INT TERM
sh "$MODDIR/engine/planner.sh" tsv > "$plan" 2>/dev/null || _fail PLAN_FAILED "字体应用计划生成失败"
count=0
while IFS='	' read -r slot src part; do
    [ -n "$slot" ] || continue
    _safe_leaf "$slot" && _safe_leaf "$src" || _fail PLAN_INVALID "应用计划包含非法槽位或字体名"
    case "$part" in
        system|system_ext|product|vendor|odm|my_product|my_stock|mi_ext|theme) ;;
        *) _fail PLAN_INVALID "应用计划包含未知分区" ;;
    esac
    [ -f "$FONTS/$src" ] && [ ! -L "$FONTS/$src" ] || _fail PLAN_FONT_MISSING "应用计划引用了不存在的字体"
    count=$((count + 1))
done < "$plan"
[ "$count" -gt 0 ] || _fail PLAN_EMPTY "应用计划为空，拒绝执行"

printf '{"ok":true,"stage":"preflight","selected":%d,"targets":%d,"rom":"%s"}\n' \
    "$(printf '%s\n' "$selected" | awk '{print NF}')" "$count" "$rom"
exit 0
