#!/system/bin/sh
# OmniFont unified environment detector. Root identity delegates to v4 detector.
MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}
. "$MODDIR/core/v4/manager-detect.sh" 2>/dev/null
_manager() {
    ofv4_detect_manager
    case "$OFV4_MANAGER" in
        magisk) echo Magisk ;; kernelsu) echo KernelSU ;; kernelsu_next) echo KernelSU-Next ;;
        sukisu) echo SukiSU ;; apatch) echo APatch ;; ambiguous) echo Ambiguous ;; *) echo Unknown ;;
    esac
}
_manager_version() { ofv4_detect_manager; [ "$OFV4_MANAGER_VERSION" != unknown ] && echo "$OFV4_MANAGER_VERSION"; }
_rom_type() {
    os=$(getprop ro.mi.os.version.name 2>/dev/null); mi=$(getprop ro.miui.ui.version.name 2>/dev/null)
    sam=$(getprop ro.build.version.oneui 2>/dev/null); oplus=$(getprop ro.build.version.oplusrom 2>/dev/null)
    oxygen=$(getprop ro.oxygen.version 2>/dev/null); flyme=$(getprop ro.build.display.id 2>/dev/null)
    vivos=$(getprop ro.vivo.os.build.display.id 2>/dev/null); brand=$(getprop ro.product.brand 2>/dev/null | tr 'A-Z' 'a-z')
    [ -n "$os" ] && { echo HyperOS; return; }; [ -n "$mi" ] && { echo MIUI; return; }
    [ -n "$sam" ] && { echo OneUI; return; }; [ -n "$oxygen" ] && { echo OxygenOS; return; }
    [ -n "$oplus" ] && { echo ColorOS; return; }; case "$flyme" in *[Ff]lyme*) echo Flyme; return ;; esac
    case "$vivos" in *[Oo]riginOS*|*[Oo]rigin*) echo OriginOS; return ;; esac
    case "$brand" in google) echo Pixel ;; *) [ -f /system/etc/fonts.xml ] && echo AOSP || echo Generic ;; esac
}
_capability() {
    cap=""
    case "$(_manager)" in Magisk|KernelSU|KernelSU-Next|SukiSU|APatch) cap=manager-module-api ;; esac
    grep -q overlay /proc/filesystems 2>/dev/null && cap="${cap:+$cap,}overlayfs"
    cap="${cap:+$cap,}bind"; echo "$cap"
}
_boot_mode() { [ "$(getprop sys.boot_completed 2>/dev/null)" = 1 ] && echo late-load || echo normal; }
_metamodule() { [ -L /data/adb/metamodule ] && readlink -f /data/adb/metamodule 2>/dev/null; }
_conflicts() {
    for m in /data/adb/modules/*/; do
        [ -d "$m" ] || continue; id=${m%/}; id=${id##*/}
        [ "$id" = omnifont ] && continue; [ -d "${m}system/fonts" ] && printf '%s ' "$id"
    done
    echo
}
case "$1" in
    manager) _manager ;; version) _manager_version ;; rom) _rom_type ;; metamodule) _metamodule ;;
    capability) _capability ;; boot-mode) _boot_mode ;; conflicts) _conflicts ;;
    json) printf '{"manager":"%s","version":"%s","rom":"%s","sdk":%s,"metamodule":"%s","capability":"%s","bootMode":"%s","conflicts":"%s"}\n' "$(_manager)" "$(_manager_version)" "$(_rom_type)" "$(getprop ro.build.version.sdk 2>/dev/null || echo 0)" "$(_metamodule)" "$(_capability)" "$(_boot_mode)" "$(_conflicts)" ;;
    *) echo "用法: detector.sh manager|version|rom|metamodule|capability|boot-mode|conflicts|json" ;;
esac
