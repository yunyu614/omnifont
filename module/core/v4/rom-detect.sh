#!/system/bin/sh
# Conservative ROM family identification. Property signals are hints, not compatibility evidence.
_ofv4_prop() { getprop "$1" 2>/dev/null | head -n 1 | tr -d '\r'; }
ofv4_detect_rom() {
    OFV4_ROM=unknown OFV4_ROM_VERSION=unknown OFV4_ROM_CONFIDENCE=none
    OFV4_ANDROID_SDK=$(_ofv4_prop ro.build.version.sdk)
    OFV4_ANDROID_RELEASE=$(_ofv4_prop ro.build.version.release)
    OFV4_FINGERPRINT=$(_ofv4_prop ro.build.fingerprint)
    OFV4_ROM_EVIDENCE="" OFV4_ROM_CONFLICT=false
    mi_hyper=$(_ofv4_prop ro.mi.os.version.name)
    mi_miui=$(_ofv4_prop ro.miui.ui.version.name)
    if [ -n "$mi_hyper" ] && [ -n "$mi_miui" ]; then
        OFV4_ROM=ambiguous OFV4_ROM_VERSION=unknown OFV4_ROM_CONFIDENCE=conflict
        OFV4_ROM_EVIDENCE="ro.mi.os.version.name;ro.miui.ui.version.name"
        OFV4_ROM_CONFLICT=true
    elif [ -n "$mi_hyper" ]; then
        OFV4_ROM=hyperos OFV4_ROM_VERSION="$mi_hyper" OFV4_ROM_CONFIDENCE=low
        OFV4_ROM_EVIDENCE="ro.mi.os.version.name"
    elif [ -n "$mi_miui" ]; then
        OFV4_ROM=miui OFV4_ROM_VERSION="$mi_miui" OFV4_ROM_CONFIDENCE=low
        OFV4_ROM_EVIDENCE="ro.miui.ui.version.name"
    elif [ -n "$(_ofv4_prop ro.build.version.oplusrom)" ]; then
        OFV4_ROM=coloros OFV4_ROM_VERSION=$(_ofv4_prop ro.build.version.oplusrom) OFV4_ROM_CONFIDENCE=low
        OFV4_ROM_EVIDENCE="ro.build.version.oplusrom"
    elif [ -n "$(_ofv4_prop ro.vivo.os.version)" ]; then
        OFV4_ROM=originos OFV4_ROM_VERSION=$(_ofv4_prop ro.vivo.os.version) OFV4_ROM_CONFIDENCE=low
        OFV4_ROM_EVIDENCE="ro.vivo.os.version"
    elif [ -n "$(_ofv4_prop ro.build.version.oneui)" ]; then
        OFV4_ROM=oneui OFV4_ROM_VERSION=$(_ofv4_prop ro.build.version.oneui) OFV4_ROM_CONFIDENCE=low
        OFV4_ROM_EVIDENCE="ro.build.version.oneui"
    elif [ -n "$(_ofv4_prop ro.build.version.emui)" ]; then
        OFV4_ROM=emui OFV4_ROM_VERSION=$(_ofv4_prop ro.build.version.emui) OFV4_ROM_CONFIDENCE=low
        OFV4_ROM_EVIDENCE="ro.build.version.emui"
    elif [ -n "$(_ofv4_prop ro.build.version.magic)" ]; then
        OFV4_ROM=magicui OFV4_ROM_VERSION=$(_ofv4_prop ro.build.version.magic) OFV4_ROM_CONFIDENCE=low
        OFV4_ROM_EVIDENCE="ro.build.version.magic"
    elif [ -n "$OFV4_FINGERPRINT" ]; then
        OFV4_ROM=aosp-derived OFV4_ROM_VERSION=unknown OFV4_ROM_CONFIDENCE=very-low
        OFV4_ROM_EVIDENCE="build.fingerprint-only"
    fi
    OFV4_MIUI_VERSION_CODE=$(_ofv4_prop ro.miui.ui.version.code)
    OFV4_MIUI_VERSION_NAME=$mi_miui
    OFV4_HYPEROS_VERSION_NAME=$mi_hyper
    OFV4_MI_DEVICE_MOD=$(_ofv4_prop ro.product.mod_device)
    OFV4_BUILD_INCREMENTAL=$(_ofv4_prop ro.build.version.incremental)
    export OFV4_ROM OFV4_ROM_VERSION OFV4_ROM_CONFIDENCE OFV4_ROM_CONFLICT OFV4_ROM_EVIDENCE
    export OFV4_ANDROID_SDK OFV4_ANDROID_RELEASE OFV4_FINGERPRINT
    export OFV4_MIUI_VERSION_CODE OFV4_MIUI_VERSION_NAME OFV4_HYPEROS_VERSION_NAME OFV4_MI_DEVICE_MOD OFV4_BUILD_INCREMENTAL
}
