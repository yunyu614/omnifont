#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
PROFILE="$ROOT/module/core/xiaomi/profile.sh"
FIXTURE="$ROOT/test/fixtures/xiaomi/k100pm-runtime-font-dump.txt"
[ -f "$PROFILE" ] && [ -f "$FIXTURE" ]
sh -n "$PROFILE"
sh -n "$ROOT/module/core/xiaomi/plan.sh"
sh -n "$ROOT/module/core/xiaomi/apply.sh"
grep -q "Roboto-Regular.ttf" "$ROOT/module/core/xiaomi/apply.sh"
grep -q "MiSansL3.otf" "$ROOT/module/core/xiaomi/apply.sh"
grep -q "preserved_original_ttc=yes" "$ROOT/module/core/xiaomi/apply.sh"
grep -q "preserved_all_oem_ttc_faces=yes" "$ROOT/module/core/xiaomi/apply.sh"
grep -q 'engine.sh" coverage' "$ROOT/module/core/xiaomi/apply.sh"
! grep -q 'ttc.sh" pack' "$ROOT/module/core/xiaomi/apply.sh"
grep -q "xiaomi_runtime_overlay" "$ROOT/module/mount/core/apply.sh"
grep -q 'verify-payload' "$ROOT/module/mount/core/apply.sh"
grep -q 'verify-payload' "$ROOT/module/core/xiaomi/apply.sh"
! grep -q 'font/rename.sh' "$ROOT/module/mount/backend/theme_copy.sh"
grep -q "mount rollback failed" "$ROOT/module/bin/restore.sh" || grep -q "magic_mount 回滚失败" "$ROOT/module/bin/restore.sh"
grep -q "__OMNIFONT_KEEP_SYSTEM_LATIN__" "$ROOT/module/core/xiaomi/apply.sh"
! grep -q '1|4|6' "$ROOT/module/font/rename.sh"
grep -q '\[ "$nid" = "6" \]' "$ROOT/module/font/rename.sh"
grep -q 'cp -p /system/fonts/NotoSansCJK-Regular.ttc "$WORK/original.ttc"' "$ROOT/module/core/xiaomi/apply.sh"
grep -q "DEVICE_PROFILE_NOT_VALIDATED" "$ROOT/module/core/xiaomi/apply.sh"
grep -q "TARGET_MAP_INCOMPLETE" "$ROOT/module/core/xiaomi/apply.sh"
grep -q 'writable.*false' "$PROFILE"
grep -q 'OEM TTC' "$ROOT/docs/XIAOMI-EDITION.md"

# Source only for deterministic property/runtime fixture tests.
OFX_TEST_SOURCE_ONLY=1 MODDIR="$ROOT/module" . "$PROFILE"
ofx_prop() {
  case "$1" in
    ro.product.brand) echo Redmi ;;
    ro.product.manufacturer) echo Xiaomi ;;
    ro.product.device) echo songyuan ;;
    ro.product.model) echo "Redmi K100PM" ;;
    ro.mi.os.version.name) echo OS4.0 ;;
    ro.miui.ui.version.name) echo V816 ;;
    ro.build.version.sdk) echo 37 ;;
    ro.build.version.release) echo 17 ;;
    *) echo "" ;;
  esac
}
ofx_detect
[ "$OFX_ROM" = hyperos ] || { echo "HyperOS+legacy MIUI properties misclassified: $OFX_ROM"; exit 1; }
[ "$OFX_ROM_VERSION" = OS4.0 ]
[ "$OFX_ROM_EVIDENCE" = ro.mi.os.version.name+legacy-miui-compat-property ]

# Exercise the apply planner's exact runtime map and transaction ownership gate
# without touching the host module directory or system font paths.
TMPROOT=$(mktemp -d)
mkdir -p "$TMPROOT/config"
OFX_TEST_SOURCE_ONLY=1 MODDIR="$ROOT/module" . "$ROOT/module/core/xiaomi/apply.sh"
# apply.sh sources profile.sh again, so re-install deterministic getprop fixture.
ofx_prop() {
  case "$1" in
    ro.product.brand) echo Redmi ;;
    ro.product.manufacturer) echo Xiaomi ;;
    ro.product.device) echo songyuan ;;
    ro.product.model) echo "Redmi K100PM" ;;
    ro.mi.os.version.name) echo OS4.0 ;;
    ro.miui.ui.version.name) echo V816 ;;
    ro.build.version.sdk) echo 37 ;;
    ro.build.version.release) echo 17 ;;
    *) echo "" ;;
  esac
}
MODDIR="$TMPROOT"
STATE="$TMPROOT/config/xiaomi-runtime-overlay.state"
OFX_RUNTIME_DUMP=$(cat "$FIXTURE")
[ "$(ofx_runtime_map_ok)" = ok ] || { echo "K100PM runtime mapping gate rejected fixture"; exit 1; }
[ "$(ofx_percent '{"ranges":{"latin":100,"cjk":64}}' cjk)" = 64 ]
printf 'system\tRoboto-Regular.ttf\tsrc.ttf\tdeadbeef\nsystem\tMiSansL3.otf\tsrc.ttf\tdeadbeef\nsystem\tNotoSansCJK-Regular.ttc\tsrc.ttc\tdeadbeef\n' > "$TMPROOT/config/mount-txn"
ofx_txn_is_ours || { echo "Xiaomi transaction ownership check rejected its own plan"; exit 1; }
printf 'system\tForeign.ttf\tsrc.ttf\tdeadbeef\n' >> "$TMPROOT/config/mount-txn"
if ofx_txn_is_ours; then echo "foreign transaction unexpectedly accepted"; exit 1; fi
rm -rf "$TMPROOT"

tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT HUP INT TERM
OFX_RUNTIME_DUMP_FILE="$FIXTURE"
ofx_plan > "$tmp"
node - "$tmp" <<'NODE'
const fs = require('node:fs');
const plan = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
if (plan.schema !== 'omnifont.xiaomi-plan.v1' || plan.ok !== true || plan.writable !== false || !Array.isArray(plan.candidates)) throw Error('schema / read-only gate: ' + JSON.stringify(plan));
const byGroup = Object.fromEntries(plan.candidates.map(x => [x.group, x]));
for (const group of ['latin-default','cjk-generic','cjk-simplified','cjk-traditional','japanese','korean']) {
  if (!byGroup[group]) throw Error('missing candidate group: ' + group);
}
if (byGroup['cjk-generic'].path !== '/system/fonts/MiSansL3.otf') throw Error('wrong zh fallback path');
if (byGroup['cjk-simplified'].ttc_index !== 2) throw Error('zh-Hans TTC face index lost');
if (byGroup['cjk-traditional'].ttc_index !== 3) throw Error('zh-Hant TTC face index lost');
if (byGroup.korean.ttc_index !== 1) throw Error('Korean TTC face index lost');
if (byGroup.japanese.ttc_index !== null) throw Error('Japanese face index should remain unspecified');
if (plan.candidates.some(x => x.group === 'emoji')) throw Error('emoji font must not be included');
console.log('Xiaomi Edition profile and runtime mapping tests: PASS');
NODE
