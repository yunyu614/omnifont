#!/system/bin/sh
# OmniFont v4 - read-only Root manager detection.
# This file must never mount, remount, write system paths, or change module state.

ofv4_detect_manager() {
    OFV4_MANAGER=unknown
    OFV4_MANAGER_VERSION=unknown
    OFV4_MANAGER_CONFIDENCE=low
    OFV4_MANAGER_EVIDENCE=""

    _ofv4_add_evidence() {
        if [ -n "$OFV4_MANAGER_EVIDENCE" ]; then
            OFV4_MANAGER_EVIDENCE="$OFV4_MANAGER_EVIDENCE;"
        fi
        OFV4_MANAGER_EVIDENCE="$OFV4_MANAGER_EVIDENCE$1"
    }

    # Explicit runtime variables are stronger than path heuristics.
    if [ "${APATCH:-}" = true ] || [ -n "${APATCH_VER:-}" ]; then
        OFV4_MANAGER=apatch
        OFV4_MANAGER_CONFIDENCE=high
        _ofv4_add_evidence "env:APATCH"
    elif [ "${KSU:-}" = true ]; then
        OFV4_MANAGER=kernelsu
        OFV4_MANAGER_CONFIDENCE=high
        _ofv4_add_evidence "env:KSU=true"
    elif [ -n "${MAGISK_VER:-}" ] || [ -n "${MAGISK_VER_CODE:-}" ]; then
        OFV4_MANAGER=magisk
        OFV4_MANAGER_CONFIDENCE=high
        _ofv4_add_evidence "env:MAGISK_VER"
    fi

    if [ "$OFV4_MANAGER" = unknown ]; then
        _adb_dir=${OFV4_ADB_DIR:-/data/adb}
        _has_ksu=0 _has_apatch=0 _has_magisk=0
        if [ -d "$_adb_dir/ksu" ] || [ -d "$_adb_dir/ksud" ] ||
           [ -e "$_adb_dir/ksunext" ] || [ -e "$_adb_dir/sukisu" ]; then _has_ksu=1; fi
        if [ -d "$_adb_dir/ap" ] || [ -d "$_adb_dir/apatch" ]; then _has_apatch=1; fi
        if [ -d "$_adb_dir/magisk" ] || [ -x "$_adb_dir/magisk/magisk" ]; then _has_magisk=1; fi
        _count=$((_has_ksu + _has_apatch + _has_magisk))
        if [ "$_count" -gt 1 ]; then
            OFV4_MANAGER=ambiguous
            OFV4_MANAGER_CONFIDENCE=low
            _ofv4_add_evidence "multiple-manager-path-signatures"
        elif [ "$_has_ksu" = 1 ]; then
            OFV4_MANAGER=kernelsu
            OFV4_MANAGER_CONFIDENCE=medium
            _ofv4_add_evidence "path:/data/adb/ksu"
        elif [ "$_has_apatch" = 1 ]; then
            OFV4_MANAGER=apatch
            OFV4_MANAGER_CONFIDENCE=medium
            _ofv4_add_evidence "path:/data/adb/ap"
        elif [ "$_has_magisk" = 1 ]; then
            OFV4_MANAGER=magisk
            OFV4_MANAGER_CONFIDENCE=medium
            _ofv4_add_evidence "path:/data/adb/magisk"
        fi
    fi

    [ "$OFV4_MANAGER" != unknown ] || _ofv4_add_evidence "no-manager-signature"
    export OFV4_MANAGER OFV4_MANAGER_VERSION OFV4_MANAGER_CONFIDENCE OFV4_MANAGER_EVIDENCE
}
