#!/system/bin/sh
set -eu
ROOT=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
SRC="$ROOT/module/mount/backend/theme_copy.sh"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/omnifont-theme-backup.XXXXXX")
trap 'rm -rf "$TMP"' EXIT INT TERM
# These fixtures test rollback of files/links, not host SELinux policy.
# Android proot can expose real labels but cannot restore them via chcon.
mkdir -p "$TMP/tools"
cat > "$TMP/tools/ls" <<'EOF'
#!/bin/sh
[ "${1:-}" != -Z ] || exit 1
exec "$OMNIFONT_REAL_LS" "$@"
EOF
OMNIFONT_REAL_LS=$(command -v ls)
export OMNIFONT_REAL_LS
chmod +x "$TMP/tools/ls"
PATH="$TMP/tools:$PATH"
export PATH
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
case "$OUT" in *'"ok":true'*'"verified":true'*) ;; *) echo "rollback failed or restore was not verified: $OUT"; exit 1 ;; esac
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
# Original target symlink + regular WebView file must both be restored.
mkdir -p "$TMP/alt/mod/bin" "$TMP/alt/system/theme/fonts" "$TMP/alt/system/fonts/theme_webview" "$TMP/alt/backup"
cp "$SRC" "$TMP/alt/mod/theme_copy.sh"
: > "$TMP/alt/mod/bin/lib-sfnt.sh"
printf 'linked-original-font' > "$TMP/alt/system/theme/fonts/original.ttf"
ln -s "original.ttf" "$TMP/alt/system/theme/fonts/Roboto-Regular.ttf"
printf 'original-webview-file' > "$TMP/alt/system/fonts/theme_webview/Roboto-Regular.ttf"
run_alt() {
    MODDIR="$TMP/alt/mod" OMNI_THEME_BACKUP="$TMP/alt/backup/theme-orig" \
    OMNI_THEME_DIR="$TMP/alt/system/theme/fonts" \
    OMNI_THEME_TARGET="$TMP/alt/system/theme/fonts/Roboto-Regular.ttf" \
    OMNI_THEME_WEBVIEW="$TMP/alt/system/fonts/theme_webview/Roboto-Regular.ttf" \
    sh "$TMP/alt/mod/theme_copy.sh" "$@"
}
OUT=$(run_alt backup) || { echo "alternate backup failed: $OUT"; exit 1; }
printf 'installed-font' > "$TMP/alt/system/theme/fonts/Roboto-Regular.ttf"
sha256sum "$TMP/alt/system/theme/fonts/Roboto-Regular.ttf" | awk '{print $1}' > "$TMP/alt/backup/theme-orig/applied.sha256"
rm -f "$TMP/alt/system/fonts/theme_webview/Roboto-Regular.ttf"
ln -s "$TMP/alt/system/theme/fonts/Roboto-Regular.ttf" "$TMP/alt/system/fonts/theme_webview/Roboto-Regular.ttf"
OUT=$(run_alt rollback) || { echo "alternate rollback failed: $OUT"; exit 1; }
[ "$(readlink "$TMP/alt/system/theme/fonts/Roboto-Regular.ttf")" = "original.ttf" ] || { echo "original target symlink not restored"; exit 1; }
[ "$(cat "$TMP/alt/system/fonts/theme_webview/Roboto-Regular.ttf")" = "original-webview-file" ] || { echo "original WebView file not restored"; exit 1; }

# Originally absent target and WebView must be removed only after a marked apply.
mkdir -p "$TMP/absent/mod/bin" "$TMP/absent/system/theme/fonts" "$TMP/absent/system/fonts/theme_webview" "$TMP/absent/backup"
cp "$SRC" "$TMP/absent/mod/theme_copy.sh"
: > "$TMP/absent/mod/bin/lib-sfnt.sh"
run_absent() {
    MODDIR="$TMP/absent/mod" OMNI_THEME_BACKUP="$TMP/absent/backup/theme-orig" \
    OMNI_THEME_DIR="$TMP/absent/system/theme/fonts" \
    OMNI_THEME_TARGET="$TMP/absent/system/theme/fonts/Roboto-Regular.ttf" \
    OMNI_THEME_WEBVIEW="$TMP/absent/system/fonts/theme_webview/Roboto-Regular.ttf" \
    sh "$TMP/absent/mod/theme_copy.sh" "$@"
}
OUT=$(run_absent backup) || { echo "absent-state backup failed: $OUT"; exit 1; }
printf 'new-font' > "$TMP/absent/system/theme/fonts/Roboto-Regular.ttf"
sha256sum "$TMP/absent/system/theme/fonts/Roboto-Regular.ttf" | awk '{print $1}' > "$TMP/absent/backup/theme-orig/applied.sha256"
ln -s "$TMP/absent/system/theme/fonts/Roboto-Regular.ttf" "$TMP/absent/system/fonts/theme_webview/Roboto-Regular.ttf"
OUT=$(run_absent rollback) || { echo "absent-state rollback failed: $OUT"; exit 1; }
[ ! -e "$TMP/absent/system/theme/fonts/Roboto-Regular.ttf" ] && [ ! -L "$TMP/absent/system/theme/fonts/Roboto-Regular.ttf" ] || { echo "originally absent target was not removed"; exit 1; }
[ ! -e "$TMP/absent/system/fonts/theme_webview/Roboto-Regular.ttf" ] && [ ! -L "$TMP/absent/system/fonts/theme_webview/Roboto-Regular.ttf" ] || { echo "originally absent WebView was not removed"; exit 1; }


# If the WebView object was independently changed after apply, rollback must
# report failure rather than claiming a fully restored state.
mkdir -p "$TMP/webview-changed/mod/bin" "$TMP/webview-changed/system/theme/fonts" "$TMP/webview-changed/system/fonts/theme_webview" "$TMP/webview-changed/backup"
cp "$SRC" "$TMP/webview-changed/mod/theme_copy.sh"
: > "$TMP/webview-changed/mod/bin/lib-sfnt.sh"
printf 'original-target' > "$TMP/webview-changed/system/theme/fonts/Roboto-Regular.ttf"
printf 'original-webview' > "$TMP/webview-changed/system/fonts/theme_webview/Roboto-Regular.ttf"
run_webview_changed() {
    MODDIR="$TMP/webview-changed/mod" OMNI_THEME_BACKUP="$TMP/webview-changed/backup/theme-orig" \
    OMNI_THEME_DIR="$TMP/webview-changed/system/theme/fonts" \
    OMNI_THEME_TARGET="$TMP/webview-changed/system/theme/fonts/Roboto-Regular.ttf" \
    OMNI_THEME_WEBVIEW="$TMP/webview-changed/system/fonts/theme_webview/Roboto-Regular.ttf" \
    sh "$TMP/webview-changed/mod/theme_copy.sh" "$@"
}
OUT=$(run_webview_changed backup) || { echo "webview-changed backup failed: $OUT"; exit 1; }
printf 'applied-target' > "$TMP/webview-changed/system/theme/fonts/Roboto-Regular.ttf"
sha256sum "$TMP/webview-changed/system/theme/fonts/Roboto-Regular.ttf" | awk '{print $1}' > "$TMP/webview-changed/backup/theme-orig/applied.sha256"
rm -f "$TMP/webview-changed/system/fonts/theme_webview/Roboto-Regular.ttf"
ln -s "$TMP/webview-changed/system/theme/fonts/Roboto-Regular.ttf" "$TMP/webview-changed/system/fonts/theme_webview/Roboto-Regular.ttf"
printf 'third-party-webview' > "$TMP/webview-changed/system/fonts/theme_webview/third-party.tmp"
rm -f "$TMP/webview-changed/system/fonts/theme_webview/Roboto-Regular.ttf"
mv "$TMP/webview-changed/system/fonts/theme_webview/third-party.tmp" "$TMP/webview-changed/system/fonts/theme_webview/Roboto-Regular.ttf"
if run_webview_changed rollback >/dev/null 2>&1; then
    echo "rollback claimed success with a third-party WebView modification"; exit 1
fi
[ "$(cat "$TMP/webview-changed/system/fonts/theme_webview/Roboto-Regular.ttf")" = "third-party-webview" ] || { echo "third-party WebView object was overwritten"; exit 1; }

echo "theme backup and rollback: pass"
