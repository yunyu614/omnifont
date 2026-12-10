#!/system/bin/sh
ROOT=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
. "$ROOT/module/core/v4/manager-detect.sh"
fail=0; pass=0
check() {
    expected="$1"
    ofv4_detect_manager
    if [ "$OFV4_MANAGER" = "$expected" ]; then pass=$((pass + 1)); echo "  PASS $expected"
    else fail=$((fail + 1)); echo "  FAIL expected=$expected actual=$OFV4_MANAGER"; fi
}
TMP_ADB=$(mktemp -d)
trap 'rm -rf "$TMP_ADB"' EXIT HUP INT TERM
OFV4_ADB_DIR="$TMP_ADB"; export OFV4_ADB_DIR
unset APATCH APATCH_VER KSU MAGISK_VER MAGISK_VER_CODE
mkdir -p "$TMP_ADB/ksu" "$TMP_ADB/magisk" "$TMP_ADB/ap"; check ambiguous
rm -rf "$TMP_ADB/ksu" "$TMP_ADB/ap"; mkdir -p "$TMP_ADB/magisk"; check magisk
rm -rf "$TMP_ADB/magisk"; mkdir -p "$TMP_ADB/ksu"; touch "$TMP_ADB/ksunext"; check kernelsu_next
rm -rf "$TMP_ADB/ksunext"; touch "$TMP_ADB/sukisu"; check sukisu
rm -rf "$TMP_ADB/ksu" "$TMP_ADB/sukisu"; mkdir -p "$TMP_ADB/ap"; check apatch
rm -rf "$TMP_ADB/ap"; mkdir -p "$TMP_ADB/ksu"; check kernelsu
KSU=true; export KSU; check kernelsu; unset KSU
echo "manager detection: pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
