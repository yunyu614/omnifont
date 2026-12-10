#!/system/bin/sh
set -eu
ROOT=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
SRC="$ROOT/module/customize.sh"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/omnifont-install-check.XXXXXX")
trap 'rm -rf "$TMP"' EXIT INT TERM
mkdir -p "$TMP"
cp "$SRC" "$TMP/customize.sh"
files="
module.prop
core/preflight.sh
core/jstr.sh
core/log.sh
core/v4/manager-detect.sh
core/v4/manager-capabilities.sh
core/xiaomi/profile.sh
core/xiaomi/plan.sh
core/xiaomi/apply.sh
mount/core/apply.sh
mount/backend/theme_copy.sh
mount/backend/magic_mount.sh
mount/backend/standalone_bind.sh
engine/mount-engine.sh
engine/boot-guard.sh
engine/adapter.sh
engine/detector.sh
engine/planner.sh
engine/classifier.sh
engine/lang.sh
bin/lib-sfnt.sh
bin/ttc.sh
font/engine.sh
font/rename.sh
post-fs-data.sh
post-mount.sh
service.sh
uninstall.sh
"
for rel in $files; do
    case "$rel" in */*) mkdir -p "$TMP/${rel%/*}" ;; esac
    printf '# test fixture\n' > "$TMP/$rel"
done
printf 'id=omnifont\nname=OmniFont\nversion=test\nversionCode=1\n' > "$TMP/module.prop"
MODDIR="$TMP" sh "$TMP/customize.sh"
[ -f "$TMP/config/installed_at" ] || { echo "valid package setup did not complete"; exit 1; }
# Every runtime-critical dependency must independently trip the gate.
for rel in $files; do
    rm -f "$TMP/$rel"
    if MODDIR="$TMP" sh "$TMP/customize.sh" >/dev/null 2>&1; then
        echo "incomplete package was accepted after removing $rel"; exit 1
    fi
    printf '# restored fixture\n' > "$TMP/$rel"
done
printf 'OmniFont install preflight: pass (%s required files)\n' "$(printf '%s\n' "$files" | awk 'NF {n++} END {print n}')"
