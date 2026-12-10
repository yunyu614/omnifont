#!/system/bin/sh
# OmniFont - Root Manager Adapter: APatch

ADAPTER_ID="APatch"

adapter_detect() {
    if [ -d /data/adb/ap ] || [ -d /data/adb/apatch ]; then return 0; fi
    command -v apd >/dev/null 2>&1 && return 0
    return 1
}

adapter_version() { apd -V 2>/dev/null | head -1; }
adapter_magic_mount() { echo "1"; }
adapter_phases() { echo "post-fs-data service"; }
adapter_modpath() { echo "/data/adb/modules/omnifont"; }
adapter_has_post_mount() { echo "0"; }
adapter_strategy() { echo "magic-mount"; }
