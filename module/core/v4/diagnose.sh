#!/system/bin/sh
# OmniFont v4 read-only environment report. No mutation is performed.
MODDIR=${0%/*}
. "$MODDIR/manager-detect.sh"
. "$MODDIR/rom-detect.sh"
. "$MODDIR/manager-capabilities.sh"
. "$MODDIR/profile-inspect.sh"

ofv4_json_escape() {
    printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\r/\\r/g; s/\n/\\n/g; s/\t/\\t/g'
}
ofv4_json_field() {
    printf '"%s":"%s"' "$1" "$(ofv4_json_escape "$2")"
}

ofv4_detect_manager
ofv4_detect_rom
ofv4_detect_manager_capabilities
ofv4_profile_inventory

printf '{'
ofv4_json_field manager "$OFV4_MANAGER"; printf ','
ofv4_json_field manager_confidence "$OFV4_MANAGER_CONFIDENCE"; printf ','
ofv4_json_field manager_evidence "$OFV4_MANAGER_EVIDENCE"; printf ','
ofv4_json_field rom "$OFV4_ROM"; printf ','
ofv4_json_field rom_version "$OFV4_ROM_VERSION"; printf ','
ofv4_json_field android_sdk "$OFV4_ANDROID_SDK"; printf ','
ofv4_json_field android_release "$OFV4_ANDROID_RELEASE"; printf ','
ofv4_json_field fingerprint "$OFV4_FINGERPRINT"; printf ','
ofv4_json_field rom_evidence "$OFV4_ROM_EVIDENCE"; printf ','
ofv4_json_field post_mount "$OFV4_HAS_POST_MOUNT"; printf ','
ofv4_json_field system_overlay "$OFV4_HAS_SYSTEM_OVERLAY"; printf ','
ofv4_json_field mount_provider "$OFV4_MOUNT_PROVIDER"; printf ','
ofv4_json_field metamodule "$OFV4_METAMODULE"; printf ','
ofv4_json_field build_device "$OFV4_BUILD_DEVICE"; printf ','
ofv4_json_field build_manufacturer "$OFV4_BUILD_MANUFACTURER"; printf ','
ofv4_json_field build_incremental "$OFV4_BUILD_INCREMENTAL"; printf ','
ofv4_json_field font_config_candidates "$OFV4_FONT_CONFIGS"; printf ','
ofv4_json_field font_config_sha256 "$OFV4_FONT_CONFIG_HASHES"; printf ','
ofv4_json_field mountinfo "$OFV4_MOUNTINFO"; printf ','
ofv4_json_field font_directories "$OFV4_FONT_DIRS"; printf ','
ofv4_json_field font_symlinks "$OFV4_FONT_LINKS"; printf ','
ofv4_json_field compatibility "read_only_inventory_only"
printf '}\n'
