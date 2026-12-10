#!/system/bin/sh
# Capability matrix is conservative. Presence of a manager does not imply a
# system overlay mechanism is installed or usable.

ofv4_detect_manager_capabilities() {
    OFV4_HAS_POST_MOUNT=unknown
    OFV4_HAS_SYSTEM_OVERLAY=unknown
    OFV4_MOUNT_PROVIDER=unknown
    OFV4_MANAGER_MODULE_DIR=/data/adb/modules

    case "${OFV4_MANAGER:-unknown}" in
        magisk)
            OFV4_HAS_POST_MOUNT=no
            OFV4_HAS_SYSTEM_OVERLAY=yes
            OFV4_MOUNT_PROVIDER=magisk-magic-mount
            ;;
        kernelsu)
            OFV4_HAS_POST_MOUNT=yes
            OFV4_HAS_SYSTEM_OVERLAY=no
            if [ -L /data/adb/metamodule ]; then
                OFV4_HAS_SYSTEM_OVERLAY=unknown
                OFV4_MOUNT_PROVIDER=metamodule-link-present-unverified
            else
                OFV4_MOUNT_PROVIDER=none-detected
            fi
            ;;
        apatch)
            OFV4_HAS_POST_MOUNT=yes
            OFV4_HAS_SYSTEM_OVERLAY=unknown
            OFV4_MOUNT_PROVIDER=apatch-overlayfs-unverified
            ;;
        *)
            OFV4_HAS_POST_MOUNT=unknown
            OFV4_HAS_SYSTEM_OVERLAY=unknown
            OFV4_MOUNT_PROVIDER=none
            ;;
    esac
    export OFV4_HAS_POST_MOUNT OFV4_HAS_SYSTEM_OVERLAY OFV4_MOUNT_PROVIDER OFV4_MANAGER_MODULE_DIR
}
