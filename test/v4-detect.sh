#!/system/bin/sh
set -eu
ROOT=${0%/*}/..
. "$ROOT/module/core/v4/manager-detect.sh"
. "$ROOT/module/core/v4/rom-detect.sh"

MOCK_ROM=hyperos
getprop() {
    case "$1:$MOCK_ROM" in
        ro.mi.os.version.name:hyperos) printf 'OS-test' ;;
        ro.miui.ui.version.name:miui) printf 'V816' ;;
        ro.build.version.oplusrom:coloros) printf '16' ;;
        ro.vivo.os.version:originos) printf '6' ;;
        ro.build.version.oneui:oneui) printf '8.0' ;;
        ro.build.version.emui:emui) printf '14' ;;
        ro.build.version.magic:magicui) printf '9' ;;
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

ofv4_detect_rom
[ "$OFV4_ROM" = hyperos ]
[ "$OFV4_ANDROID_SDK" = 35 ]
MOCK_ROM=miui; ofv4_detect_rom; [ "$OFV4_ROM" = miui ]
MOCK_ROM=coloros; ofv4_detect_rom; [ "$OFV4_ROM" = coloros ]
MOCK_ROM=originos; ofv4_detect_rom; [ "$OFV4_ROM" = originos ]
MOCK_ROM=oneui; ofv4_detect_rom; [ "$OFV4_ROM" = oneui ]
MOCK_ROM=emui; ofv4_detect_rom; [ "$OFV4_ROM" = emui ]
MOCK_ROM=magicui; ofv4_detect_rom; [ "$OFV4_ROM" = magicui ]
printf 'v4 detection tests: PASS\n'
