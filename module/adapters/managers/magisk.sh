#!/system/bin/sh
# OmniFont - Root Manager Adapter: Magisk
#
# 约定：adapter 只回答"能力"，不做任何挂载。
# 由 detector.sh / mount-engine.sh 调用。

ADAPTER_ID="Magisk"

adapter_detect() {
    [ -d /data/adb/magisk ] && [ -f /data/adb/magisk/magisk ] && return 0
    return 1
}

adapter_version() {
    /data/adb/magisk/magisk -v 2>/dev/null | head -1
}

# 是否支持模块 system/ 自动映射（magic mount）
adapter_magic_mount() { echo "1"; }

# 支持的启动脚本阶段
adapter_phases() { echo "post-fs-data post-mount service"; }

# 模块目录
adapter_modpath() { echo "/data/adb/modules/omnifont"; }

# 是否需要 post-mount（Magisk 有，且保证执行）
adapter_has_post_mount() { echo "1"; }

# 挂载策略建议：magic-mount（模块 system 映射）
adapter_strategy() { echo "magic-mount"; }
