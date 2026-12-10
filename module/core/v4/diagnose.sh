#!/system/bin/sh
# OmniFont v4 read-only environment report. No mutation is performed.
MODDIR=${0%/*}
. "$MODDIR/manager-detect.sh"
. "$MODDIR/rom-detect.sh"

ofv4_json_escape() {
    printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\r/\\r/g; s/\n/\\n/g; s/\t/\\t/g'
}
ofv4_json_field() {
    printf '"%s":"%s"' "$1" "$(ofv4_json_escape "$2")"
}

ofv4_detect_manager
ofv4_detect_rom

printf '{'
ofv4_json_field manager "$OFV4_MANAGER"; printf ','
ofv4_json_field manager_confidence "$OFV4_MANAGER_CONFIDENCE"; printf ','
ofv4_json_field manager_evidence "$OFV4_MANAGER_EVIDENCE"; printf ','
ofv4_json_field rom "$OFV4_ROM"; printf ','
ofv4_json_field rom_version "$OFV4_ROM_VERSION"; printf ','
ofv4_json_field android_sdk "$OFV4_ANDROID_SDK"; printf ','
ofv4_json_field android_release "$OFV4_ANDROID_RELEASE"; printf ','
ofv4_json_field fingerprint "$OFV4_FINGERPRINT"; printf ','
ofv4_json_field rom_evidence "$OFV4_ROM_EVIDENCE"
printf ','
ofv4_json_field compatibility "detection_only"
printf '}\n'
