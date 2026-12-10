#!/system/bin/sh
# Read-only manager/provider capability inventory. Never executes provider scripts.
ofv4_inspect_metamodule() {
    OFV4_METAMODULE=none
    OFV4_PROVIDER_ID=unknown OFV4_PROVIDER_DECLARED_ID=unknown OFV4_PROVIDER_NAME=unknown
    OFV4_PROVIDER_VERSION=unknown OFV4_PROVIDER_VERSION_CODE=unknown
    OFV4_PROVIDER_VALIDATION=unknown OFV4_PROVIDER_ACTIVE=unknown
    OFV4_PROVIDER_DISABLED=unknown OFV4_PROVIDER_SKIP_MOUNT=unknown OFV4_PROVIDER_REMOVE_PENDING=unknown
    OFV4_PROVIDER_MOUNT_OBSERVED=unknown OFV4_PROVIDER_EVIDENCE=""
    _adb_dir=${OFV4_ADB_DIR:-/data/adb}
    _modules_dir=${OFV4_MODULES_DIR:-$_adb_dir/modules}
    _meta_link=${OFV4_METAMODULE_LINK:-$_adb_dir/metamodule}
    [ -L "$_meta_link" ] || { [ -e "$_meta_link" ] && OFV4_PROVIDER_EVIDENCE=metamodule-path-not-symlink; return 0; }
    _target=""
    if command -v readlink >/dev/null 2>&1; then
        _target=$(readlink -f "$_meta_link" 2>/dev/null)
        [ -n "$_target" ] || _target=$(readlink "$_meta_link" 2>/dev/null)
    fi
    [ -n "$_target" ] || { OFV4_METAMODULE=unresolved-link; OFV4_PROVIDER_VALIDATION=unresolved; OFV4_PROVIDER_EVIDENCE=metamodule-link-target-unresolved; return 0; }
    case "$_target" in "$_modules_dir"/*) ;; *) OFV4_METAMODULE=external-or-unexpected-target; OFV4_PROVIDER_VALIDATION=rejected-target; OFV4_PROVIDER_EVIDENCE=target-outside-module-directory; return 0 ;; esac
    _module_dir=$_target
    OFV4_METAMODULE=$_target
    OFV4_PROVIDER_ID=${_module_dir##*/}
    _module_prop=$_module_dir/module.prop
    if [ ! -f "$_module_prop" ] || [ ! -r "$_module_prop" ]; then
        OFV4_PROVIDER_VALIDATION=missing-module-prop
        OFV4_PROVIDER_EVIDENCE=module-prop-missing-or-unreadable
        return 0
    fi
    _marker=$(awk -F= '$1=="metamodule" {sub(/^[ \t]+/, "", $2); sub(/[ \t]+$/, "", $2); print $2; exit}' "$_module_prop" 2>/dev/null)
    case "$_marker" in 1|true|TRUE) ;; *) OFV4_PROVIDER_VALIDATION=not-marked-metamodule; OFV4_PROVIDER_EVIDENCE=metamodule-marker-missing; return 0 ;; esac
    OFV4_PROVIDER_DECLARED_ID=$(awk -F= '$1=="id" {sub(/^[ \t]+/, "", $2); print $2; exit}' "$_module_prop" 2>/dev/null)
    if [ "$OFV4_PROVIDER_DECLARED_ID" != "$OFV4_PROVIDER_ID" ]; then
        OFV4_PROVIDER_VALIDATION=module-id-mismatch
        OFV4_PROVIDER_EVIDENCE=module-prop-id-does-not-match-link-target
        return 0
    fi
    OFV4_PROVIDER_NAME=$(awk -F= '$1=="name" {sub(/^[ \t]+/, "", $2); print $2; exit}' "$_module_prop" 2>/dev/null)
    OFV4_PROVIDER_VERSION=$(awk -F= '$1=="version" {sub(/^[ \t]+/, "", $2); print $2; exit}' "$_module_prop" 2>/dev/null)
    OFV4_PROVIDER_VERSION_CODE=$(awk -F= '$1=="versionCode" {sub(/^[ \t]+/, "", $2); print $2; exit}' "$_module_prop" 2>/dev/null)
    [ -n "$OFV4_PROVIDER_NAME" ] || OFV4_PROVIDER_NAME=unknown
    [ -n "$OFV4_PROVIDER_VERSION" ] || OFV4_PROVIDER_VERSION=unknown
    [ -n "$OFV4_PROVIDER_VERSION_CODE" ] || OFV4_PROVIDER_VERSION_CODE=unknown
    OFV4_PROVIDER_VALIDATION=metadata-confirmed
    OFV4_PROVIDER_EVIDENCE=active-link-and-module-prop-metamodule-marker
    if [ -e "$_module_dir/disable" ]; then OFV4_PROVIDER_DISABLED=true; OFV4_PROVIDER_ACTIVE=false
    else OFV4_PROVIDER_DISABLED=false; OFV4_PROVIDER_ACTIVE=unknown; fi
    [ -e "$_module_dir/skip_mount" ] && OFV4_PROVIDER_SKIP_MOUNT=true || OFV4_PROVIDER_SKIP_MOUNT=false
    [ -e "$_module_dir/remove" ] && OFV4_PROVIDER_REMOVE_PENDING=true || OFV4_PROVIDER_REMOVE_PENDING=false
    # Provider metadata does not prove a successful mount in this namespace.
}
ofv4_detect_manager_capabilities() {
    OFV4_HAS_POST_MOUNT=unknown OFV4_HAS_SYSTEM_OVERLAY=unknown
    OFV4_MOUNT_PROVIDER=unknown
    OFV4_MANAGER_MODULE_DIR=${OFV4_MODULES_DIR:-${OFV4_ADB_DIR:-/data/adb}/modules}
    ofv4_inspect_metamodule
    case "${OFV4_MANAGER:-unknown}" in
        magisk) OFV4_HAS_POST_MOUNT=no; OFV4_MOUNT_PROVIDER=magisk-magic-mount-available-unverified ;;
        kernelsu|kernelsu_next|sukisu)
            OFV4_HAS_POST_MOUNT=yes
            if [ "$OFV4_PROVIDER_VALIDATION" = metadata-confirmed ] && [ "$OFV4_PROVIDER_DISABLED" = false ] && [ "$OFV4_PROVIDER_SKIP_MOUNT" = false ] && [ "$OFV4_PROVIDER_REMOVE_PENDING" = false ]; then OFV4_MOUNT_PROVIDER=metamodule-present-unverified
            elif [ "$OFV4_PROVIDER_SKIP_MOUNT" = true ]; then OFV4_MOUNT_PROVIDER=metamodule-skip-mount-flag
            elif [ "$OFV4_PROVIDER_REMOVE_PENDING" = true ]; then OFV4_MOUNT_PROVIDER=metamodule-remove-pending
            else OFV4_MOUNT_PROVIDER=none-or-unverified; fi ;;
        apatch)
            OFV4_HAS_POST_MOUNT=yes
            if [ "$OFV4_PROVIDER_VALIDATION" = metadata-confirmed ] && [ "$OFV4_PROVIDER_DISABLED" = false ] && [ "$OFV4_PROVIDER_SKIP_MOUNT" = false ] && [ "$OFV4_PROVIDER_REMOVE_PENDING" = false ]; then OFV4_MOUNT_PROVIDER=metamodule-present-unverified
            elif [ "$OFV4_PROVIDER_SKIP_MOUNT" = true ]; then OFV4_MOUNT_PROVIDER=metamodule-skip-mount-flag
            elif [ "$OFV4_PROVIDER_REMOVE_PENDING" = true ]; then OFV4_MOUNT_PROVIDER=metamodule-remove-pending
            else OFV4_MOUNT_PROVIDER=apatch-provider-unknown; fi ;;
        *) OFV4_HAS_POST_MOUNT=unknown; OFV4_MOUNT_PROVIDER=unknown ;;
    esac
    OFV4_HAS_SYSTEM_OVERLAY=unknown
    export OFV4_HAS_POST_MOUNT OFV4_HAS_SYSTEM_OVERLAY OFV4_MOUNT_PROVIDER OFV4_MANAGER_MODULE_DIR
    export OFV4_METAMODULE OFV4_PROVIDER_ID OFV4_PROVIDER_DECLARED_ID OFV4_PROVIDER_NAME
    export OFV4_PROVIDER_VERSION OFV4_PROVIDER_VERSION_CODE OFV4_PROVIDER_VALIDATION
    export OFV4_PROVIDER_ACTIVE OFV4_PROVIDER_DISABLED OFV4_PROVIDER_SKIP_MOUNT OFV4_PROVIDER_REMOVE_PENDING
    export OFV4_PROVIDER_MOUNT_OBSERVED OFV4_PROVIDER_EVIDENCE
}
