#!/system/bin/sh
# Xiaomi Edition planning facade. Read-only until a device-specific backend
# passes all profile, font compatibility, mount-provider and recovery gates.
MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/../.." 2>/dev/null && pwd)}
exec sh "$MODDIR/core/xiaomi/profile.sh" plan
