#!/system/bin/sh
# OmniFont unified adapter dispatcher; manager identity has one source of truth.
MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}
. "$MODDIR/core/v4/manager-detect.sh" 2>/dev/null
_manager_id() {
    ofv4_detect_manager
    case "$OFV4_MANAGER" in
        magisk) echo Magisk ;; kernelsu) echo KernelSU ;; kernelsu_next) echo KernelSU-Next ;;
        sukisu) echo SukiSU ;; apatch) echo APatch ;; ambiguous) echo Ambiguous ;; *) echo Generic ;;
    esac
}
_load_manager() {
    m=$(_manager_id)
    case "$m" in
        Magisk) ADAPTER_FILE="$MODDIR/adapters/managers/magisk.sh" ;;
        KernelSU) ADAPTER_FILE="$MODDIR/adapters/managers/kernelsu.sh" ;;
        KernelSU-Next) ADAPTER_FILE="$MODDIR/adapters/managers/ksunext.sh" ;;
        SukiSU) ADAPTER_FILE="$MODDIR/adapters/managers/sukisu.sh" ;;
        APatch) ADAPTER_FILE="$MODDIR/adapters/managers/apatch.sh" ;;
        *) ADAPTER_FILE="" ;;
    esac
    if [ -n "$ADAPTER_FILE" ] && [ -f "$ADAPTER_FILE" ]; then . "$ADAPTER_FILE" 2>/dev/null; else ADAPTER_FILE=""; fi
    echo "$m"
}
_load_rom() {
    rom=$(sh "$MODDIR/engine/detector.sh" rom 2>/dev/null)
    case "$rom" in
        HyperOS) ADAPTER_FILE="$MODDIR/adapters/roms/hyperos.sh" ;;
        MIUI) ADAPTER_FILE="$MODDIR/adapters/roms/miui.sh" ;;
        *) echo Unsupported; return 0 ;;
    esac
    if [ -f "$ADAPTER_FILE" ]; then
        unset ROM_ID
        . "$ADAPTER_FILE" 2>/dev/null
        echo "$ROM_ID"
    else
        echo Unsupported
    fi
}
_mgr_id=$(_load_manager); _rom_id=$(_load_rom)
_capability() {
    m="$_mgr_id"; _load_manager >/dev/null
    ver=$(adapter_version 2>/dev/null | head -1); [ -n "$ver" ] || ver=unknown
    api=unknown
    case "$m" in Magisk) api=magisk-module ;; KernelSU|KernelSU-Next|SukiSU) api=ksu-module ;; APatch) api=ap-module ;; Generic|Ambiguous) api=none ;; esac
    mm=0; mmt=""
    for d in hybrid_mount magic_mount; do
        if [ -f "/data/adb/modules/$d/module.prop" ] && grep -q '^metamodule=1' "/data/adb/modules/$d/module.prop" 2>/dev/null; then mm=1; mmt="${mmt:+$mmt,}$d"; fi
    done
    se=$(getenforce 2>/dev/null || echo unknown); sysmount=0
    for f in "$MODDIR"/system/fonts/*.ttf "$MODDIR"/system/fonts/*.otf "$MODDIR"/system/fonts/*.ttc; do
        [ -f "$f" ] && [ ! -L "$f" ] && { sysmount=1; break; }
    done
    level=capability_detected; reason="挂载尚未经过设备实测"; backend=$(adapter_strategy 2>/dev/null || echo unknown)
    case "$m" in Generic|Ambiguous) level=unsupported; reason="管理器未识别或存在多个管理器特征，拒绝猜测"; backend=unsupported ;; esac
    if [ "$se" = Enforcing ] && [ "$sysmount" = 0 ] && [ "$mm" = 0 ] && [ "$m" != Magisk ] && [ "$m" != Generic ] && [ "$m" != Ambiguous ]; then
        level=needs_provider; reason="SELinux Enforcing，未检测到已声明的 metamodule；挂载能力未证实"; backend=unsupported
    fi
    printf '{"ok":true,"manager":"%s","manager_version":"%s","module_api":"%s","metamodule_detected":%s,"metamodule_type":"%s","system_mount":%s,"selinux":"%s","backend":"%s","support_level":"%s","reason":"%s"}\n' "$m" "$ver" "$api" "$mm" "$mmt" "$sysmount" "$se" "$backend" "$level" "$reason"
}
case "$1" in
    manager) echo "$_mgr_id" ;; rom) echo "$_rom_id" ;; capability) _capability ;;
    strategy|font-dirs|font-xmls|protect|theme-chain)
        field="$1"
        if [ "$_rom_id" != HyperOS ] && [ "$_rom_id" != MIUI ]; then
            case "$field" in strategy) echo unsupported ;; font-dirs|font-xmls|protect|theme-chain) echo "" ;; esac
            exit 0
        fi
        for f in "$MODDIR/adapters/roms/"*.sh; do
            [ -f "$f" ] || continue; unset ROM_ID; . "$f" 2>/dev/null
            [ "$ROM_ID" = "$_rom_id" ] || continue
            case "$field" in strategy) rom_strategy 2>/dev/null ;; font-dirs) rom_font_dirs 2>/dev/null ;; font-xmls) rom_font_xmls 2>/dev/null ;; protect) rom_protect 2>/dev/null ;; theme-chain) rom_theme_chain 2>/dev/null ;; esac
            exit 0
        done
        case "$field" in strategy) echo module-mount ;; font-dirs) echo "/system/fonts /system_ext/fonts /product/fonts" ;; font-xmls) echo /system/etc/fonts.xml ;; theme-chain) echo 0 ;; esac
        ;;
    magic|has-post-mount)
        [ "$_mgr_id" != Generic ] && [ "$_mgr_id" != Ambiguous ] || { echo 0; exit 0; }
        _load_manager >/dev/null
        if [ "$1" = magic ]; then adapter_magic_mount 2>/dev/null; else adapter_has_post_mount 2>/dev/null; fi
        ;;
    json) printf '{"manager":"%s","rom":"%s","strategy":"%s"}\n' "$_mgr_id" "$_rom_id" "$(sh "$0" strategy 2>/dev/null)" ;;
    *) echo "用法: adapter.sh manager|rom|capability|strategy|font-dirs|font-xmls|protect|theme-chain|magic|has-post-mount|json" ;;
esac
