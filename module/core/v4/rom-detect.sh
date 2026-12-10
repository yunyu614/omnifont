#!/system/bin/sh
# OmniFont v4 - conservative ROM identification; detection is not compatibility proof.

_ofv4_prop() {
    getprop "$1" 2>/dev/null | head -n 1 | tr -d '\r'
}

ofv4_detect_rom() {
    OFV4_ROM=unknown
    OFV4_ROM_VERSION=unknown
    OFV4_ANDROID_SDK=$(_ofv4_prop ro.build.version.sdk)
    OFV4_ANDROID_RELEASE=$(_ofv4_prop ro.build.version.release)
    OFV4_FINGERPRINT=$(_ofv4_prop ro.build.fingerprint)
    OFV4_ROM_EVIDENCE=""

    _ofv4_rom_evidence() {
        [ -n "$OFV4_ROM_EVIDENCE" ] && OFV4_ROM_EVIDENCE="$OFV4_ROM_EVIDENCE;"
        OFV4_ROM_EVIDENCE="$OFV4_ROM_EVIDENCE$1"
    }

    v=$(_ofv4_prop ro.mi.os.version.name)
    if [ -n "$v" ]; then
        OFV4_ROM=hyperos; OFV4_ROM_VERSION="$v"; _ofv4_rom_evidence "ro.mi.os.version.name"
    else
        v=$(_ofv4_prop ro.miui.ui.version.name)
        if [ -n "$v" ]; then
            OFV4_ROM=miui; OFV4_ROM_VERSION="$v"; _ofv4_rom_evidence "ro.miui.ui.version.name"
        elif [ -n "$(_ofv4_prop ro.build.version.oplusrom)" ]; then
            OFV4_ROM=coloros; OFV4_ROM_VERSION=$(_ofv4_prop ro.build.version.oplusrom); _ofv4_rom_evidence "ro.build.version.oplusrom"
        elif [ -n "$(_ofv4_prop ro.vivo.os.version)" ]; then
            OFV4_ROM=originos; OFV4_ROM_VERSION=$(_ofv4_prop ro.vivo.os.version); _ofv4_rom_evidence "ro.vivo.os.version"
        elif [ -n "$(_ofv4_prop ro.build.version.oneui)" ]; then
            OFV4_ROM=oneui; OFV4_ROM_VERSION=$(_ofv4_prop ro.build.version.oneui); _ofv4_rom_evidence "ro.build.version.oneui"
        elif [ -n "$(_ofv4_prop ro.build.version.emui)" ]; then
            OFV4_ROM=emui; OFV4_ROM_VERSION=$(_ofv4_prop ro.build.version.emui); _ofv4_rom_evidence "ro.build.version.emui"
        elif [ -n "$(_ofv4_prop ro.build.version.magic)" ]; then
            OFV4_ROM=magicui; OFV4_ROM_VERSION=$(_ofv4_prop ro.build.version.magic); _ofv4_rom_evidence "ro.build.version.magic"
        elif [ -n "$OFV4_FINGERPRINT" ]; then
            OFV4_ROM=aosp-derived; OFV4_ROM_VERSION=unknown; _ofv4_rom_evidence "build.fingerprint-only"
        fi
    fi

    export OFV4_ROM OFV4_ROM_VERSION OFV4_ANDROID_SDK OFV4_ANDROID_RELEASE OFV4_FINGERPRINT OFV4_ROM_EVIDENCE
}
