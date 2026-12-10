#!/system/bin/sh
set -eu
ROOT=${0%/*}/..
. "$ROOT/module/core/v4/manager-capabilities.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/modules/meta-overlayfs"
cat > "$tmp/modules/meta-overlayfs/module.prop" <<'EOF'
id=meta-overlayfs
name=Meta OverlayFS
version=2.0.1
versionCode=201
metamodule=1
EOF
ln -s "$tmp/modules/meta-overlayfs" "$tmp/metamodule"
OFV4_ADB_DIR="$tmp" OFV4_MODULES_DIR="$tmp/modules" OFV4_METAMODULE_LINK="$tmp/metamodule"
OFV4_MANAGER=kernelsu
ofv4_detect_manager_capabilities
[ "$OFV4_PROVIDER_ID" = meta-overlayfs ]
[ "$OFV4_PROVIDER_DECLARED_ID" = meta-overlayfs ]
[ "$OFV4_PROVIDER_NAME" = "Meta OverlayFS" ]
[ "$OFV4_PROVIDER_VERSION" = 2.0.1 ]
[ "$OFV4_PROVIDER_VERSION_CODE" = 201 ]
[ "$OFV4_PROVIDER_VALIDATION" = metadata-confirmed ]
[ "$OFV4_PROVIDER_DISABLED" = false ]
[ "$OFV4_PROVIDER_ACTIVE" = unknown ]
[ "$OFV4_HAS_SYSTEM_OVERLAY" = unknown ]
[ "$OFV4_MOUNT_PROVIDER" = metamodule-present-unverified ]
touch "$tmp/modules/meta-overlayfs/disable"
ofv4_detect_manager_capabilities
[ "$OFV4_PROVIDER_DISABLED" = true ]
[ "$OFV4_PROVIDER_ACTIVE" = false ]
[ "$OFV4_MOUNT_PROVIDER" = none-or-unverified ]
rm "$tmp/modules/meta-overlayfs/disable"
touch "$tmp/modules/meta-overlayfs/skip_mount"
ofv4_detect_manager_capabilities
[ "$OFV4_PROVIDER_SKIP_MOUNT" = true ]
[ "$OFV4_MOUNT_PROVIDER" = metamodule-skip-mount-flag ]
rm "$tmp/modules/meta-overlayfs/skip_mount"
touch "$tmp/modules/meta-overlayfs/remove"
ofv4_detect_manager_capabilities
[ "$OFV4_PROVIDER_REMOVE_PENDING" = true ]
[ "$OFV4_MOUNT_PROVIDER" = metamodule-remove-pending ]
rm "$tmp/modules/meta-overlayfs/remove"
mkdir -p "$tmp/elsewhere"
rm "$tmp/metamodule"; ln -s "$tmp/elsewhere" "$tmp/metamodule"
ofv4_detect_manager_capabilities
[ "$OFV4_PROVIDER_VALIDATION" = rejected-target ]
[ "$OFV4_PROVIDER_ID" = unknown ]
rm "$tmp/metamodule"
mkdir -p "$tmp/modules/not-meta"
printf 'id=not-meta\nname=Not Meta\nversion=1\n' > "$tmp/modules/not-meta/module.prop"
ln -s "$tmp/modules/not-meta" "$tmp/metamodule"
ofv4_detect_manager_capabilities
[ "$OFV4_PROVIDER_VALIDATION" = not-marked-metamodule ]
rm "$tmp/metamodule"
printf 'id=wrong-id\nname=Wrong ID\nversion=1\nmetamodule=1\n' > "$tmp/modules/not-meta/module.prop"
ln -s "$tmp/modules/not-meta" "$tmp/metamodule"
ofv4_detect_manager_capabilities
[ "$OFV4_PROVIDER_VALIDATION" = module-id-mismatch ]
rm "$tmp/metamodule"
OFV4_MANAGER=magisk
ofv4_detect_manager_capabilities
[ "$OFV4_MOUNT_PROVIDER" = magisk-magic-mount-available-unverified ]
[ "$OFV4_HAS_SYSTEM_OVERLAY" = unknown ]
OFV4_MANAGER=apatch
ofv4_detect_manager_capabilities
[ "$OFV4_MOUNT_PROVIDER" = apatch-provider-unknown ]
[ "$OFV4_HAS_SYSTEM_OVERLAY" = unknown ]
printf 'v4 manager capability tests: PASS\n'
