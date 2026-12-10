#!/system/bin/sh
set -eu
ROOT=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
MM="$ROOT/module/mount/backend/magic_mount.sh"
TMP=$(mktemp -d "/tmp/omnifont-mount.XXXXXX")
trap 'rm -rf "$TMP"' 0 HUP INT TERM

mkdir -p "$TMP/fonts" "$TMP/config" \
    "$TMP/system/fonts" "$TMP/system/product/fonts" "$TMP/system/vendor/fonts" \
    "$TMP/system-view/fonts" "$TMP/system-view/product/fonts"
printf 'base-font' > "$TMP/fonts/base.ttf"
printf 'new-font' > "$TMP/fonts/new.ttf"

# Legacy OmniFont links are migrated away; unrelated links must remain untouched.
ln -s "$TMP/fonts/base.ttf" "$TMP/system/fonts/A.ttf"
ln -s "$TMP/fonts/base.ttf" "$TMP/system/product/fonts/B.ttf"
ln -s /system/fonts/External.ttf "$TMP/system/vendor/fonts/External.ttf"

printf 'C.ttf\tnew.ttf\tsystem\nD.ttf\tnew.ttf\tproduct\n' > "$TMP/plan.tsv"
OUT=$(OMNI_TEST_MODE=1 MODDIR="$TMP" sh "$MM" apply "$TMP/plan.tsv")
case "$OUT" in *'"ok":true'*) ;; *) echo "apply failed: $OUT"; exit 1 ;; esac
[ -f "$TMP/system/fonts/C.ttf" ] && [ ! -L "$TMP/system/fonts/C.ttf" ]
[ -f "$TMP/system/product/fonts/D.ttf" ] && [ ! -L "$TMP/system/product/fonts/D.ttf" ]
cmp -s "$TMP/fonts/new.ttf" "$TMP/system/fonts/C.ttf"
cmp -s "$TMP/fonts/new.ttf" "$TMP/system/product/fonts/D.ttf"
[ ! -e "$TMP/system/fonts/A.ttf" ] && [ ! -L "$TMP/system/fonts/A.ttf" ]
[ ! -e "$TMP/system/product/fonts/B.ttf" ] && [ ! -L "$TMP/system/product/fonts/B.ttf" ]
[ -L "$TMP/system/vendor/fonts/External.ttf" ]

# Payload verification checks the module files; live verification checks the manager view.
OUT=$(OMNI_TEST_MODE=1 MODDIR="$TMP" sh "$MM" verify-payload)
case "$OUT" in *'"ok":true'*) ;; *) echo "payload verify failed: $OUT"; exit 1 ;; esac
# Runtime-generated TTC/source workdirs may be ephemeral after apply. The
# transaction hash must still verify the installed payload without source files.
mv "$TMP/fonts/new.ttf" "$TMP/fonts/new.ttf.saved"
OUT=$(OMNI_TEST_MODE=1 MODDIR="$TMP" sh "$MM" verify-payload)
case "$OUT" in *'"ok":true'*) ;; *) echo "payload verify without source failed: $OUT"; exit 1 ;; esac
mv "$TMP/fonts/new.ttf.saved" "$TMP/fonts/new.ttf"
cp -p "$TMP/system/fonts/C.ttf" "$TMP/system-view/fonts/C.ttf"
cp -p "$TMP/system/product/fonts/D.ttf" "$TMP/system-view/product/fonts/D.ttf"
OUT=$(OMNI_TEST_MODE=1 OMNI_SYSTEM_ROOT="$TMP/system-view" MODDIR="$TMP" sh "$MM" verify)
case "$OUT" in *'"ok":true'*) ;; *) echo "live verify failed: $OUT"; exit 1 ;; esac
printf 'tampered' > "$TMP/system-view/product/fonts/D.ttf"
OUT=$(OMNI_TEST_MODE=1 OMNI_SYSTEM_ROOT="$TMP/system-view" MODDIR="$TMP" sh "$MM" verify 2>/dev/null || true)
case "$OUT" in *'"ok":false'*) ;; *) echo "live mismatch was not detected: $OUT"; exit 1 ;; esac

# A foreign slot must never be overwritten; current OmniFont files stay intact.
printf 'External.ttf\tnew.ttf\tvendor\n' > "$TMP/plan-conflict.tsv"
OUT=$(OMNI_TEST_MODE=1 MODDIR="$TMP" sh "$MM" apply "$TMP/plan-conflict.tsv" 2>/dev/null || true)
case "$OUT" in *'"ok":false'*) ;; *) echo "expected slot conflict rejection: $OUT"; exit 1 ;; esac
[ -f "$TMP/system/fonts/C.ttf" ]
[ -f "$TMP/system/product/fonts/D.ttf" ]
[ -L "$TMP/system/vendor/fonts/External.ttf" ]

# Kill after replacing old slots but before writing the new transaction.
printf 'E.ttf\tnew.ttf\tsystem\n' > "$TMP/plan2.tsv"
set +e
OMNI_TEST_MODE=1 OMNI_TEST_KILL_BEFORE_TXN=1 MODDIR="$TMP" sh "$MM" apply "$TMP/plan2.tsv" >/dev/null 2>&1
set -e
[ -f "$TMP/system/fonts/E.ttf" ]
[ ! -e "$TMP/system/fonts/C.ttf" ]
OUT=$(OMNI_TEST_MODE=1 MODDIR="$TMP" sh "$MM" rollback)
case "$OUT" in *'"ok":true'*) ;; *) echo "rollback failed: $OUT"; exit 1 ;; esac
[ -f "$TMP/system/fonts/C.ttf" ]
[ -f "$TMP/system/product/fonts/D.ttf" ]
[ ! -e "$TMP/system/fonts/E.ttf" ]
[ -L "$TMP/system/vendor/fonts/External.ttf" ]

# Without a transaction, only legacy symlinks into this module's font library are removed.
ln -s "$TMP/fonts/new.ttf" "$TMP/system/fonts/F.ttf"
OUT=$(OMNI_TEST_MODE=1 MODDIR="$TMP" sh "$MM" rollback)
case "$OUT" in *'"ok":true'*) ;; *) echo "legacy rollback failed: $OUT"; exit 1 ;; esac
[ ! -e "$TMP/system/fonts/F.ttf" ] && [ ! -L "$TMP/system/fonts/F.ttf" ]
[ -L "$TMP/system/vendor/fonts/External.ttf" ]

echo "multi-partition physical mount transaction and live verification: pass"
