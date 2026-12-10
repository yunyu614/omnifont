#!/system/bin/sh
# OmniFont v4 - read-only, single-source Root manager detection.
ofv4_detect_manager() {
    OFV4_MANAGER=unknown OFV4_MANAGER_VERSION=unknown OFV4_MANAGER_CONFIDENCE=low OFV4_MANAGER_EVIDENCE=""
    _adb_dir=${OFV4_ADB_DIR:-/data/adb}
    _ev() { [ -n "$OFV4_MANAGER_EVIDENCE" ] && OFV4_MANAGER_EVIDENCE="$OFV4_MANAGER_EVIDENCE;"; OFV4_MANAGER_EVIDENCE="$OFV4_MANAGER_EVIDENCE$1"; }
    if [ "${APATCH:-}" = true ] || [ -n "${APATCH_VER:-}" ]; then OFV4_MANAGER=apatch OFV4_MANAGER_CONFIDENCE=high OFV4_MANAGER_VERSION=${APATCH_VER:-unknown}; _ev env:APATCH
    elif [ "${KSU:-}" = true ]; then OFV4_MANAGER=kernelsu OFV4_MANAGER_CONFIDENCE=high; _ev env:KSU
    elif [ -n "${MAGISK_VER:-}" ] || [ -n "${MAGISK_VER_CODE:-}" ]; then OFV4_MANAGER=magisk OFV4_MANAGER_CONFIDENCE=high OFV4_MANAGER_VERSION=${MAGISK_VER:-unknown}; _ev env:MAGISK
    fi
    if [ "$OFV4_MANAGER" = unknown ]; then
        _ksu=0; _ap=0; _magisk=0
        if [ -d "$_adb_dir/ksu" ] || [ -e "$_adb_dir/ksud" ] || [ -e "$_adb_dir/ksunext" ] || [ -e "$_adb_dir/sukisu" ]; then _ksu=1; fi
        if [ -d "$_adb_dir/ap" ] || [ -d "$_adb_dir/apatch" ]; then _ap=1; fi
        if [ -d "$_adb_dir/magisk" ]; then _magisk=1; fi
        _ksu_ver=""
        if [ "$_ksu" = 1 ] && command -v ksud >/dev/null 2>&1; then _ksu_ver=$(ksud -V 2>/dev/null | head -1); fi
        _suki=0; _next=0
        [ -e "$_adb_dir/sukisu" ] && _suki=1
        [ -e "$_adb_dir/ksunext" ] && _next=1
        case "$_ksu_ver" in *[Ss]uki[Ss][Uu]*) _suki=1 ;; *[Nn]ext*) _next=1 ;; esac
        if [ "$_suki" = 1 ] && [ "$_next" = 1 ]; then OFV4_MANAGER=ambiguous
        elif [ "$_suki" = 1 ]; then OFV4_MANAGER=sukisu
        elif [ "$_next" = 1 ]; then OFV4_MANAGER=kernelsu_next
        elif [ "$_ksu" = 1 ]; then OFV4_MANAGER=kernelsu
        fi
        _count=$((_ksu + _ap + _magisk))
        if [ "$_count" -gt 1 ]; then OFV4_MANAGER=ambiguous; _ev multiple-manager-path-signatures
        elif [ "$_count" -eq 1 ] && [ "$OFV4_MANAGER" = unknown ]; then
            if [ "$_ap" = 1 ]; then OFV4_MANAGER=apatch; fi
            if [ "$_magisk" = 1 ]; then OFV4_MANAGER=magisk; fi
        fi
        if [ "$OFV4_MANAGER" != unknown ] && [ "$OFV4_MANAGER" != ambiguous ]; then OFV4_MANAGER_CONFIDENCE=medium; _ev filesystem-signature; fi
    fi
    case "$OFV4_MANAGER" in
        magisk) [ "$OFV4_MANAGER_VERSION" != unknown ] || OFV4_MANAGER_VERSION=$("$_adb_dir/magisk/magisk" -v 2>/dev/null | head -1) ;;
        kernelsu|kernelsu_next|sukisu) [ "$OFV4_MANAGER_VERSION" != unknown ] || OFV4_MANAGER_VERSION=$(ksud -V 2>/dev/null | head -1) ;;
        apatch) [ "$OFV4_MANAGER_VERSION" != unknown ] || OFV4_MANAGER_VERSION=$(apd -V 2>/dev/null | head -1) ;;
    esac
    [ -n "$OFV4_MANAGER_VERSION" ] || OFV4_MANAGER_VERSION=unknown
    [ "$OFV4_MANAGER" != unknown ] || _ev no-manager-signature
    export OFV4_MANAGER OFV4_MANAGER_VERSION OFV4_MANAGER_CONFIDENCE OFV4_MANAGER_EVIDENCE
}
