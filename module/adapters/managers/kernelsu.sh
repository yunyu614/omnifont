#!/system/bin/sh
# OmniFont - Root Manager Adapter: KernelSU
# 与 KernelSU Next / SukiSU 的差异由各自 adapter 负责，这里只认基础 KernelSU。

ADAPTER_ID="KernelSU"

adapter_detect() {
    [ -d /data/adb/ksu ] || command -v ksud >/dev/null 2>&1 || return 1
    # 排除 Next / SukiSU
    [ -d /data/adb/ksunext ] && return 1
    [ -f /data/adb/sukisu ] && return 1
    if command -v ksud >/dev/null 2>&1; then
        ksud -V 2>/dev/null | grep -qiE 'sukisu|next' && return 1
    fi
    return 0
}

adapter_version() { ksud -V 2>/dev/null | head -1; }
adapter_magic_mount() { echo "1"; }
adapter_phases() { echo "post-fs-data post-mount service"; }
adapter_modpath() { echo "/data/adb/modules/omnifont"; }
adapter_has_post_mount() { echo "1"; }
adapter_strategy() { echo "magic-mount"; }
