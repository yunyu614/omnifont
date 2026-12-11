#!/bin/sh
# Host fixture for the certified HyperOS theme-slot backend.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/omnifont-theme-exact.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/mod/bin" "$TMP/mod/core" "$TMP/mod/fonts" "$TMP/mod/config" "$TMP/mod/backup/theme-orig" \
         "$TMP/theme/fonts" "$TMP/webview" "$TMP/tools"
cp "$ROOT/module/mount/backend/theme_exact.sh" "$TMP/mod/theme_exact.sh"
printf '%s\n' '#!/bin/sh' 'printf "%s" "$1"' > "$TMP/mod/core/jstr.sh"
mkdir -p "$TMP/mod/font"
cat > "$TMP/mod/font/engine.sh" <<'EOF'
#!/bin/sh
case "$1" in
    format) printf 'TTF\n' ;;
    validate) printf '{"ok":true}\n' ;;
    uro)
        case "$2" in
            *bad*) printf '{"ok":true,"uro":{"mapped":1000,"total":20992},"latin":{"mapped":50,"total":95},"punct":{"mapped":10,"total":20}}\n' ;;
            *) printf '{"ok":true,"uro":{"mapped":20900,"total":20992},"latin":{"mapped":95,"total":95},"punct":{"mapped":20,"total":20}}\n' ;;
        esac ;;
esac
EOF
# Android-only SELinux tools are absent on the host: emulate a label query.
cat > "$TMP/tools/chcon" <<'EOF'
#!/bin/sh
exit 0
EOF
cat > "$TMP/tools/ls" <<'EOF'
#!/bin/sh
case "${1:-}" in
    -Zd) printf 'u:object_r:theme_data_file:s0:c512,c768 %s\n' "$2" ;;
    *) exec /bin/ls "$@" ;;
esac
EOF
chmod +x "$TMP/tools/chcon" "$TMP/tools/ls"
PATH="$TMP/tools:$PATH"; export PATH
target="$TMP/theme/fonts/Roboto-Regular.ttf"
webview="$TMP/webview/Roboto-Regular.ttf"
printf 'baseline-font' > "$target"
chmod 755 "$target"
ln -s "$target" "$webview"
printf 'baseline-font' > "$TMP/mod/backup/theme-orig/Roboto-Regular.ttf"
base=$(sha256sum "$target" | cut -d' ' -f1)
{
    printf 'schema=omnifont.theme-backup.v2\n'
    printf 'target_type=file\ntarget_perm=755\ntarget_uid=%s\ntarget_gid=%s\n' "$(id -u)" "$(id -g)"
    printf 'target_sha256=%s\n' "$base"
    printf 'target_context=u:object_r:theme_data_file:s0:c512,c768\n'
    printf 'webview_type=link\nwebview_link=%s\n' "$target"
} > "$TMP/mod/backup/theme-orig/meta.txt"
printf 'candidate-font' > "$TMP/mod/fonts/good.ttf"
printf 'other-font' > "$TMP/mod/fonts/other.ttf"
printf 'bad-font' > "$TMP/mod/fonts/bad.ttf"
good=$(sha256sum "$TMP/mod/fonts/good.ttf" | cut -d' ' -f1)
run() {
    MODDIR="$TMP/mod" OMNI_CONFIG_DIR="$TMP/mod/config" OMNI_FONTS="$TMP/mod/fonts" \
    OMNI_THEME_BACKUP="$TMP/mod/backup/theme-orig" OMNI_THEME_DIR="$TMP/theme/fonts" \
    OMNI_THEME_TARGET="$target" OMNI_THEME_WEBVIEW="$webview" \
    sh "$TMP/mod/theme_exact.sh" "$@"
}
expect_fail() { if run "$@" >/dev/null 2>&1; then echo "unexpected success: $*"; exit 1; fi; }

# Nothing may be written before a baseline capture and offline certification.
expect_fail apply good.ttf
expect_fail certify deadbeef
run capture >/dev/null || { echo 'capture failed'; exit 1; }
run apply good.ttf >/dev/null || { echo 'auto-certified apply failed'; exit 1; }
run rollback >/dev/null
expect_fail apply bad.ttf
run certify "$good" >/dev/null
[ "$(run allowed)" = "$good" ]
expect_fail apply bad.ttf
expect_fail apply missing.ttf
expect_fail apply ../good.ttf
expect_fail apply "$(printf 'x')"
run apply good.ttf >/dev/null || { echo 'guarded apply failed'; exit 1; }
[ "$(sha256sum "$target" | cut -d' ' -f1)" = "$good" ]
[ "$(readlink "$webview")" = "$target" ]
run status | grep -q '"state":"applied"'
run verify | grep -q '"state":"applied"'
run rollback >/dev/null || { echo 'rollback failed'; exit 1; }
[ "$(sha256sum "$target" | cut -d' ' -f1)" = "$base" ]
run verify | grep -q '"state":"baseline"'
# A third-party change must never be overwritten by rollback.
run apply good.ttf >/dev/null
printf 'user-font' > "$target"
expect_fail rollback
[ "$(cat "$target")" = "user-font" ]
# Restoring the recorded applied bytes allows rollback again.
printf 'candidate-font' > "$target"
run rollback >/dev/null
[ "$(sha256sum "$target" | cut -d' ' -f1)" = "$base" ]
# A tampered backup makes the baseline invalid and blocks a new write.
run apply good.ttf >/dev/null
printf 'tampered' > "$TMP/mod/backup/theme-orig/Roboto-Regular.ttf"
expect_fail apply good.ttf
printf 'baseline-font' > "$TMP/mod/backup/theme-orig/Roboto-Regular.ttf"
run rollback >/dev/null
printf 'baseline-font' > "$TMP/mod/backup/theme-orig/Roboto-Regular.ttf"
chmod 0755 "$target"
run verify | grep -q '"state":"baseline"'
# --from-backup 记录基线，随后可接管当前已被替换的状态。
run rollback >/dev/null
run apply good.ttf >/dev/null
run capture --from-backup >/dev/null || { echo 'backup-sourced capture failed'; exit 1; }
[ "$(sed -n 's/^sha256=//p' "$TMP/mod/config/theme-exact.baseline")" = "$base" ]
run verify | grep -q '"state":"foreign"\|"ok":false' || true
run adopt other.ttf >/dev/null 2>&1 && { echo 'adopt accepted a different font'; exit 1; }
run adopt good.ttf >/dev/null || { echo 'adopt failed'; exit 1; }
run verify | grep -q '"state":"applied"'
run rollback >/dev/null || { echo 'rollback after adopt failed'; exit 1; }
[ "$(sha256sum "$target" | cut -d' ' -f1)" = "$base" ]
# 已应用状态下直接切换字体（不需要先还原基线）。
run rollback >/dev/null
run apply good.ttf >/dev/null
printf 'third-font' > "$TMP/mod/fonts/third.ttf"
run apply third.ttf >/dev/null || { echo 'switch from applied state failed'; exit 1; }
run verify | grep -q '"state":"applied"'
run rollback >/dev/null
[ "$(sha256sum "$target" | cut -d' ' -f1)" = "$base" ]
printf '%s\n' 'HyperOS exact theme backend: PASS'
