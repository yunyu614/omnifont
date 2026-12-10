#!/system/bin/sh
set -eu
ROOT=${0%/*}/..
. "$ROOT/module/core/v4/manager-detect.sh"
. "$ROOT/module/core/v4/rom-detect.sh"

# Mock only property lookup; no device writes.
getprop() {
    case "$1" in
        ro.mi.os.version.name) printf 'OS-test' ;;
        ro.build.version.sdk) printf '35' ;;
        ro.build.version.release) printf '15' ;;
        ro.build.fingerprint) printf 'test/device/fingerprint' ;;
        *) printf '' ;;
    esac
}
APATCH=true
KSU=true
ofv4_detect_manager
[ "$OFV4_MANAGER" = apatch ]
[ "$OFV4_MANAGER_CONFIDENCE" = high ]
unset APATCH
ofv4_detect_manager
[ "$OFV4_MANAGER" = kernelsu ]
[ "$OFV4_MANAGER_CONFIDENCE" = high ]
ofv4_detect_rom
[ "$OFV4_ROM" = hyperos ]
[ "$OFV4_ANDROID_SDK" = 35 ]
printf 'v4 detection tests: PASS\n'
