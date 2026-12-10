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
        if [ -d /data/adb/ksu ] || [ -d /data/adb/ksud ]; then
            OFV4_MANAGER=kernelsu
            OFV4_MANAGER_CONFIDENCE=medium
            _ofv4_add_evidence "path:/data/adb/ksu"
        elif [ -d /data/adb/ap ] || [ -d /data/adb/apatch ]; then
            OFV4_MANAGER=apatch
            OFV4_MANAGER_CONFIDENCE=medium
            _ofv4_add_evidence "path:/data/adb/ap"
        elif [ -d /data/adb/magisk ] || [ -x /data/adb/magisk/magisk ]; then
            OFV4_MANAGER=magisk
            OFV4_MANAGER_CONFIDENCE=medium
            _ofv4_add_evidence "path:/data/adb/magisk"
        fi
    fi

    [ "$OFV4_MANAGER" != unknown ] || _ofv4_add_evidence "no-manager-signature"
    export OFV4_MANAGER OFV4_MANAGER_VERSION OFV4_MANAGER_CONFIDENCE OFV4_MANAGER_EVIDENCE
}
