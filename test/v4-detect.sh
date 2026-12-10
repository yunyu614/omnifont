#!/system/bin/sh
set -eu
ROOT=${0%/*}/..
. "$ROOT/module/core/v4/manager-detect.sh"
. "$ROOT/module/core/v4/rom-detect.sh"

MOCK_ROM=hyperos
getprop() {
    case "$1" in
        ro.mi.os.version.name) [ "$MOCK_ROM" = hyperos ] && printf 'OS-test' ;;
        ro.miui.ui.version.name) [ "$MOCK_ROM" = miui ] && printf 'V816' ;;
        ro.build.version.oplusrom) [ "$MOCK_ROM" = coloros ] && printf '16' ;;
        ro.vivo.os.version) [ "$MOCK_ROM" = originos ] && printf '6' ;;
        ro.build.version.oneui) [ "$MOCK_ROM" = oneui ] && printf '8.0' ;;
        ro.build.version.emui) [ "$MOCK_ROM" = emui ] && printf '14' ;;
        ro.build.version.magic) [ "$MOCK_ROM" = magicui ] && printf '9' ;;
        ro.miui.ui.version.code) [ "$MOCK_ROM" = miui ] && printf '816' ;;
        ro.product.mod_device) printf 'test_global' ;;
        ro.build.version.incremental) printf 'test-build' ;;
        ro.build.version.sdk) printf '35' ;;
        ro.build.version.release) printf '15' ;;
        ro.build.fingerprint) printf 'test/device/fingerprint' ;;
        *) printf '' ;;
    esac
}

# Explicit APatch identity wins over the KSU compatibility flag.
APATCH=true
KSU=true
ofv4_detect_manager
[ "$OFV4_MANAGER" = apatch ]
[ "$OFV4_MANAGER_CONFIDENCE" = high ]
unset APATCH
ofv4_detect_manager
[ "$OFV4_MANAGER" = kernelsu ]
[ "$OFV4_MANAGER_CONFIDENCE" = high ]
unset KSU

# Path probes must detect a single manager and reject ambiguous signatures.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/ksu"
OFV4_ADB_DIR="$tmp"
ofv4_detect_manager
[ "$OFV4_MANAGER" = kernelsu ]
mkdir -p "$tmp/magisk"
ofv4_detect_manager
[ "$OFV4_MANAGER" = ambiguous ]
rm -rf "$tmp/ksu" "$tmp/magisk"
mkdir -p "$tmp/ksunext"
ofv4_detect_manager
[ "$OFV4_MANAGER" = kernelsu_next ]
rm -rf "$tmp/ksunext"
: > "$tmp/sukisu"
ofv4_detect_manager
[ "$OFV4_MANAGER" = sukisu ]
rm -f "$tmp/sukisu"
mkdir -p "$tmp/apatch"
ofv4_detect_manager
[ "$OFV4_MANAGER" = apatch ]

# Exercise each ROM family without depending on the CI host.
for pair in hyperos:hyperos miui:miui coloros:coloros originos:originos oneui:oneui emui:emui magicui:magicui; do
    MOCK_ROM=${pair%%:*}
    expected=${pair#*:}
    ofv4_detect_rom
    [ "$OFV4_ROM" = "$expected" ] || {
        echo "ROM detection failed: expected=$expected actual=$OFV4_ROM" >&2
        exit 1
    }
done
[ "$OFV4_ROM_CONFIDENCE" = low ]
MOCK_ROM=both
getprop() { case "$1" in ro.mi.os.version.name) printf 'OS-test' ;; ro.miui.ui.version.name) printf 'V816' ;; ro.build.version.sdk) printf '35' ;; *) printf '' ;; esac; }
ofv4_detect_rom
[ "$OFV4_ROM" = ambiguous ]
[ "$OFV4_ROM_CONFIDENCE" = conflict ]
[ "$OFV4_ROM_CONFLICT" = true ]
[ "$OFV4_ANDROID_SDK" = 35 ]
printf 'v4 detection tests: PASS\n'
