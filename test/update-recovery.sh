#!/system/bin/sh
set -eu
ROOT=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
HELPER="$ROOT/module/safety/recover-update.sh"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/omnifont-recover.XXXXXX")
trap 'rm -rf "$TMP"' EXIT INT TERM

mkdir -p "$TMP/safety/update-backup-test"
BK="$TMP/safety/update-backup-test"
for d in bin core engine font mount adapters webroot; do
    mkdir -p "$TMP/$d" "$BK/$d"
    echo "broken-$d" > "$TMP/$d/state"
    echo "backup-$d" > "$BK/$d/state"
done
for f in module.prop post-fs-data.sh service.sh uninstall.sh customize.sh post-mount.sh; do
    echo "broken-$f" > "$TMP/$f"
    echo "backup-$f" > "$BK/$f"
done
mkdir -p "$BK/safety"
cp "$HELPER" "$BK/safety/recover-update.sh"
printf 'phase=switching\nbackup=%s\nfrom=v3.0.0-r5\nto=v3.0.0-r6\n' "$BK" > "$TMP/safety/update-txn"

MODDIR="$TMP" sh "$HELPER"

[ "$(cat "$TMP/bin/state")" = "backup-bin" ]
[ "$(cat "$TMP/engine/state")" = "backup-engine" ]
[ "$(cat "$TMP/post-fs-data.sh")" = "backup-post-fs-data.sh" ]
grep -q '^phase=recovered$' "$TMP/safety/update-txn"
[ ! -f "$TMP/disable" ]

echo "update recovery: pass"
