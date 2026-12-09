#!/system/bin/sh
# OmniFont - Root Manager Adapter: Generic（未知管理器）
#
# 不知道就保守：只做 theme-copy，不做 magic mount 假设。

ADAPTER_ID="Generic"

adapter_detect() { return 0; }
adapter_version() { echo ""; }
adapter_magic_mount() { echo "0"; }
adapter_phases() { echo "service"; }
adapter_modpath() { echo "/data/adb/modules/omnifont"; }
adapter_has_post_mount() { echo "0"; }
adapter_strategy() { echo "theme-copy"; }
