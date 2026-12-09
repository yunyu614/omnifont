#!/system/bin/sh
# OmniFont - Root Manager Adapter: SukiSU Ultra

ADAPTER_ID="SukiSU"

adapter_detect() {
    [ -f /data/adb/sukisu ] || [ -d /data/adb/sukisu ] && return 0
    command -v ksud >/dev/null 2>&1 && ksud -V 2>/dev/null | grep -qi sukisu && return 0
    return 1
}

adapter_version() { ksud -V 2>/dev/null | head -1; }
adapter_magic_mount() { echo "1"; }
adapter_phases() { echo "post-fs-data post-mount service"; }
adapter_modpath() { echo "/data/adb/modules/omnifont"; }
adapter_has_post_mount() { echo "1"; }
adapter_strategy() { echo "magic-mount"; }
