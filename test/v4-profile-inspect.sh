#!/system/bin/sh
set -eu
ROOT=${0%/*}/..
. "$ROOT/module/core/v4/profile-inspect.sh"
getprop() { printf 'fixture'; }
tmp=$(mktemp)
ns="$tmp.ns"
trap 'rm -f "$tmp" "$ns"' EXIT HUP INT TERM
ln -s 'mnt:[12345]' "$ns"
OFV4_MOUNT_NAMESPACE_PATH=$ns
export OFV4_MOUNT_NAMESPACE_PATH
cat > "$tmp" <<'EOF'
1 0 8:1 / / rw - ext4 /dev/root rw
20 1 0:42 / /system rw - overlay overlay rw
21 20 8:3 /fonts /system/fonts rw - ext4 /dev/block/dm-3 rw
30 1 8:8 / /home rw - ext4 /dev/block/dm-8 rw
40 1 8:9 / /data/system/theme/fonts rw - ext4 /dev/block/dm-9 rw
EOF
OFV4_MOUNTINFO_PATH=$tmp
export OFV4_MOUNTINFO_PATH
ofv4_profile_inventory
[ "$OFV4_MOUNTINFO_STATUS" = filtered-target-relevant ] || { echo "mountinfo status mismatch"; exit 1; }
[ "$OFV4_MOUNT_NAMESPACE" = "mnt:[12345]" ] || { echo "mount namespace mismatch"; exit 1; }
[ "$OFV4_COLLECTOR_PID" -gt 0 ] || { echo "collector PID missing"; exit 1; }
printf '%s\n' "$OFV4_MOUNTINFO" | grep -q ' /system '
printf '%s\n' "$OFV4_MOUNTINFO" | grep -q ' /system/fonts '
printf '%s\n' "$OFV4_MOUNTINFO" | grep -q ' /data/system/theme/fonts '
if printf '%s\n' "$OFV4_MOUNTINFO" | grep -q ' /home '; then
  echo "unrelated mountpoint leaked into profile"
  exit 1
fi
[ "$(printf '%s\n' "$OFV4_MOUNTINFO" | wc -l | tr -d ' ')" -eq 4 ] || { echo "mountinfo line preservation failed"; exit 1; }
echo "v4 profile mountinfo capture tests: PASS"
