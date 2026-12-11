#!/system/bin/sh
# Controlled device acceptance helper, deliberately not wired into the module.
# Applies one exact candidate or restores the exact captured theme baseline.
set -eu
umask 077
base=9768989c95efd09fc4b0ea741548aaf3b2a2acca0e180f711ce2a36ff4396ef0
module=/data/adb/modules/omnifont
dir=/data/system/theme/fonts
target=$dir/Roboto-Regular.ttf
webview=/data/system/fonts/theme_webview/Roboto-Regular.ttf
backup=$module/backup/theme-orig/Roboto-Regular.ttf
label=u:object_r:theme_data_file:s0:c512,c768
theme_sha() { value=$(sha256sum "$1") || return 1; printf '%s\n' "${value%% *}"; }
metadata() {
    test -f "$1" && test ! -L "$1" && test "$(stat -c '%a:%u:%g:%h' "$1")" = 755:6101:6101:1 &&
        test "$(ls -Zd "$1" | awk 'NR==1 {print $1}')" = "$label"
}
test "$(id -u)" = 0
[ "$(getprop ro.build.fingerprint)" = 'Redmi/songyuan/songyuan:17/CP2A.260605.016/OS4.0.9.0.XGNCNXM:user/release-keys' ]
[ "$(getenforce)" = Enforcing ]
[ "$(realpath "$dir")" = "$dir" ]
[ "$(readlink "$webview")" = "$target" ]
[ -f "$backup" ] && [ ! -L "$backup" ] && [ "$(theme_sha "$backup")" = "$base" ]
case "${1:-}:$#" in
    apply:3) source=$module/fonts/$2; before=$base; after=$3 ;;
    restore:3) source=$backup; before=$3; after=$base ;;
    *) exit 2 ;;
esac
[ "${#after}" = 64 ] && [ "${#before}" = 64 ] || exit 2
case "$after$before" in *[!0-9a-f]*) exit 2 ;; esac
[ -f "$source" ] && [ ! -L "$source" ] && [ "$(theme_sha "$source")" = "$after" ]
lock=$dir/.omnifont-acceptance-lock
mkdir "$lock"
tmp=
cleanup() { [ -z "$tmp" ] || rm -f "$tmp"; rmdir "$lock"; }
trap cleanup EXIT
trap 'exit 1' INT TERM HUP
metadata "$target"
[ "$(theme_sha "$target")" = "$before" ]
# Prepare and inspect the complete inode before the same-directory rename.
tmp=$(mktemp "$dir/.omnifont-acceptance.XXXXXX")
cp "$source" "$tmp"
[ "$(theme_sha "$tmp")" = "$after" ]
chown 6101:6101 "$tmp"
chmod 755 "$tmp"
chcon "$label" "$tmp"
metadata "$tmp"
sync "$tmp"
[ "$(theme_sha "$target")" = "$before" ] && metadata "$target"
[ "$(readlink "$webview")" = "$target" ]
mv -T "$tmp" "$target" </dev/null
tmp=
sync "$dir"
metadata "$target" && [ "$(theme_sha "$target")" = "$after" ] && [ "$(readlink "$webview")" = "$target" ]
printf 'bytes-verified %s %s\n' "$1" "$after"
