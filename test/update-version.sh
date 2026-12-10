#!/system/bin/sh
ROOT=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
MODDIR="$ROOT/module"
export MODDIR
# Source the updater to test its pure version comparator; the unknown command only
# prints usage and does not start network or update operations.
. "$MODDIR/bin/update.sh" __version_test__ >/dev/null 2>&1 || true

PASS=0
FAIL=0
check() {
    label="$1"; expected="$2"; shift 2
    if ver_gt "$@"; then got=true; else got=false; fi
    if [ "$got" = "$expected" ]; then
        PASS=$((PASS + 1)); echo "  ✓ $label"
    else
        FAIL=$((FAIL + 1)); echo "  ✗ $label (expected $expected, got $got)"
    fi
}
check "r7 > r6" true v3.0.0-r7 v3.0.0-r6
check "r6 is not > r7" false v3.0.0-r6 v3.0.0-r7
check "patch > prior revision" true v3.0.1 v3.0.0-r6
check "major/minor comparison" true v4.0.0 v3.9.9
check "equal version is not newer" false v3.0.0-r6 v3.0.0-r6
echo "version comparator: pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
