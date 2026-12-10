#!/system/bin/sh
set -eux
ROOT=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
SRC="$ROOT/module/mount/backend/theme_copy.sh"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/omnifont-theme-backup.XXXXXX")
trap 'rm -rf "$TMP"' EXIT INT TERM
mkdir -p "$TMP/mod/bin" "$TMP/system/theme/fonts" "$TMP/system/fonts/theme_webview" "$TMP/backup"
cp "$SRC" "$TMP/mod/theme_copy.sh"
: > "$TMP/mod/bin/lib-sfnt.sh"
printf 'original-theme-font' > "$TMP/system/theme/fonts/Roboto-Regular.ttf"
printf 'original-webview-target' > "$TMP/system/fonts/original.ttf"
ln -s "$TMP/system/fonts/original.ttf" "$TMP/system/fonts/theme_webview/Roboto-Regular.ttf"
run() {
    MODDIR="$TMP/mod" OMNI_THEME_BACKUP="$TMP/backup/theme-orig" \
    OMNI_THEME_DIR="$TMP/system/theme/fonts" \
    OMNI_THEME_TARGET="$TMP/system/theme/fonts/Roboto-Regular.ttf" \
    OMNI_THEME_WEBVIEW="$TMP/system/fonts/theme_webview/Roboto-Regular.ttf" \
    sh "$TMP/mod/theme_copy.sh" "$@"
}
OUT=$(run backup) || { rc=$?; echo "backup failed rc=$rc output=$OUT"; exit 1; }
case "$OUT" in *'"backup":"verified"'*) ;; *) echo "backup failed: $OUT"; exit 1 ;; esac
OUT=$(run backup-status) || { rc=$?; echo "backup-status failed rc=$rc output=$OUT"; exit 1; }
case "$OUT" in *'"valid":true'*) ;; *) echo "backup status failed: $OUT"; exit 1 ;; esac

# Simulate successful replacement and verify restoration of both original objects.
printf 'omnifont-installed-font' > "$TMP/system/theme/fonts/Roboto-Regular.ttf"
sha256sum "$TMP/system/theme/fonts/Roboto-Regular.ttf" | awk '{print $1}' > "$TMP/backup/theme-orig/applied.sha256"
rm "$TMP/system/fonts/theme_webview/Roboto-Regular.ttf"
ln -s "$TMP/system/theme/fonts/Roboto-Regular.ttf" "$TMP/system/fonts/theme_webview/Roboto-Regular.ttf"
OUT=$(run rollback)
case "$OUT" in *'"ok":true'*) ;; *) echo "rollback failed: $OUT"; exit 1 ;; esac
[ "$(cat "$TMP/system/theme/fonts/Roboto-Regular.ttf")" = "original-theme-font" ] || { echo "theme target not restored"; exit 1; }
[ "$(readlink "$TMP/system/fonts/theme_webview/Roboto-Regular.ttf")" = "$TMP/system/fonts/original.ttf" ] || { echo "webview link not restored"; exit 1; }

# Repeating rollback after a successful restore must remain harmless and successful.
OUT=$(run rollback) || { rc=$?; echo "idempotent rollback failed rc=$rc output=$OUT"; exit 1; }
case "$OUT" in *'"ok":true'*) ;; *) echo "idempotent rollback returned failure: $OUT"; exit 1 ;; esac

# A third-party modification must never be overwritten by OmniFont rollback.
printf 'omnifont-installed-font' > "$TMP/system/theme/fonts/Roboto-Regular.ttf"
sha256sum "$TMP/system/theme/fonts/Roboto-Regular.ttf" | awk '{print $1}' > "$TMP/backup/theme-orig/applied.sha256"
printf 'user-replaced-font' > "$TMP/system/theme/fonts/Roboto-Regular.ttf"
if run rollback >/dev/null 2>&1; then
    echo "rollback overwrote or accepted third-party target modification"; exit 1
fi
[ "$(cat "$TMP/system/theme/fonts/Roboto-Regular.ttf")" = "user-replaced-font" ] || { echo "third-party font was overwritten"; exit 1; }

# Corrupt backup must be rejected before any restoration.
printf 'corrupted-backup' > "$TMP/backup/theme-orig/Roboto-Regular.ttf"
if run backup-status >/dev/null 2>&1; then
    echo "corrupted backup was accepted"; exit 1
fi
echo "theme backup and rollback: pass"
