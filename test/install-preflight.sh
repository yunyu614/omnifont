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
core/xiaomi/legacy-boot-gate.sh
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
# Isolate fixed Android paths without adding runtime environment overrides.
mkdir -p "$TMP/old/config" "$TMP/old/fonts" "$TMP/old/backup"
sed -e 's|_OLD_MODDIR=/data/adb/modules/omnifont|_OLD_MODDIR="$MODDIR/old"|' \
    -e 's|/data/adb/omnifont/vault/fonts|$MODDIR/unused-vault|g' "$SRC" > "$TMP/customize.sh"
for state in mount-txn manual xiaomi-runtime-overlay.state xiaomi-legacy-rollback-pending.tsv; do
    printf 'old state\n' > "$TMP/old/config/$state"
done
printf 'font.ttf\n' > "$TMP/old/config/current"
printf 'font bytes\n' > "$TMP/old/fonts/font.ttf"
printf 'backup bytes\n' > "$TMP/old/backup/original.ttf"
MODDIR="$TMP" sh "$TMP/customize.sh"
[ -f "$TMP/config/installed_at" ] || { echo "valid package setup did not complete"; exit 1; }
for item in config/current fonts/font.ttf backup/original.ttf; do cmp "$TMP/old/$item" "$TMP/$item"; done
for state in mount-txn manual xiaomi-runtime-overlay.state xiaomi-legacy-rollback-pending.tsv; do
    [ ! -e "$TMP/config/$state" ] && [ -s "$TMP/old/config/$state" ] || exit 1
done
# Every runtime-critical dependency must independently trip the gate.
for rel in $files; do
    rm -f "$TMP/$rel"
    if MODDIR="$TMP" sh "$TMP/customize.sh" >/dev/null 2>&1; then
        echo "incomplete package was accepted after removing $rel"; exit 1
    fi
    printf '# restored fixture\n' > "$TMP/$rel"
done
printf 'OmniFont install preflight: pass (%s required files)\n' "$(printf '%s\n' "$files" | awk 'NF {n++} END {print n}')"
