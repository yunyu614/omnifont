#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
PROFILE="$ROOT/module/core/xiaomi/profile.sh"
FIXTURE="$ROOT/test/fixtures/xiaomi/k100pm-runtime-font-dump.txt"
[ -f "$PROFILE" ] && [ -f "$FIXTURE" ]
sh -n "$PROFILE"
sh -n "$ROOT/module/core/xiaomi/plan.sh"
sh -n "$ROOT/module/core/xiaomi/apply.sh"
grep -q "TARGET_MAP_INCOMPLETE" "$ROOT/module/core/xiaomi/apply.sh"
grep -q 'mi_fonts_customization.xml' "$ROOT/module/core/xiaomi/profile.sh"
grep -q 'new-locale-family/prepend' "$ROOT/module/core/xiaomi/apply.sh"
# The former write path must stay removed until all runtime families are mapped.
! grep -q 'OFX_MOUNT_FONTS_DIR=.*magic_mount.sh.*apply' "$ROOT/module/core/xiaomi/apply.sh"
! grep -q 'cp -p .*MiSansL3' "$ROOT/module/core/xiaomi/apply.sh"
! grep -q 'ttc.sh.*pack' "$ROOT/module/core/xiaomi/apply.sh"
grep -q "xiaomi_runtime_overlay" "$ROOT/module/mount/core/apply.sh"
grep -q "K100PM 字体写入被安全门禁阻止" "$ROOT/module/mount/core/apply.sh"
grep -q 'id="btnXiaomiApply" disabled' "$ROOT/module/webroot/app.js"
grep -q "magic_mount 回滚失败" "$ROOT/module/bin/restore.sh"
grep -q 'writable.*false' "$PROFILE"
grep -q 'mi_fonts_customization.xml' "$ROOT/docs/XIAOMI-EDITION.md"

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

# Exercise the write-denial response and transaction ownership gate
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
apply_out=$(ofx_apply 2>/dev/null) && { echo "incomplete K100PM map unexpectedly accepted"; exit 1; }
case "$apply_out" in *'"code":"TARGET_MAP_INCOMPLETE"'*) ;; *) echo "unexpected apply denial: $apply_out"; exit 1 ;; esac
blocked_line=$(grep -n 'if \[ "$backend" = "xiaomi_runtime_overlay" \]' "$ROOT/module/mount/core/apply.sh" | cut -d: -f1)
txn_line=$(grep -n '^txn=' "$ROOT/module/mount/core/apply.sh" | head -1 | cut -d: -f1)
[ -n "$blocked_line" ] && [ -n "$txn_line" ] && [ "$blocked_line" -lt "$txn_line" ] || {
  echo "K100PM guard must execute before current.txn is created"; exit 1;
}
mkdir -p "$TMPROOT/system/fonts"
printf 'legacy-marker\n' > "$STATE"
journal="$TMPROOT/config/mount-txn"
printf 'txn=fixture\nparts=system\ncount=3\n---\n' > "$journal"
for slot in Roboto-Regular.ttf MiSansL3.otf NotoSansCJK-Regular.ttc; do
  printf 'fixture-%s\n' "$slot" > "$TMPROOT/system/fonts/$slot"
  printf 'system\t%s\tsrc.ttf\t%s\n' "$slot" "$(ofx_sha "$TMPROOT/system/fonts/$slot")" >> "$journal"
done
ofx_txn_is_ours || { echo "Xiaomi transaction ownership check rejected valid owned plan"; exit 1; }
cp "$journal" "$journal.good"
sed 's/MiSansL3.otf/Roboto-Regular.ttf/' "$journal.good" > "$journal"
if ofx_txn_is_ours; then echo "duplicate slots unexpectedly accepted"; exit 1; fi
cp "$journal.good" "$journal"
printf 'system\tForeign.ttf\tsrc.ttf\tdeadbeef\n' >> "$journal"
if ofx_txn_is_ours; then echo "foreign transaction unexpectedly accepted"; exit 1; fi
cp "$journal.good" "$journal"
printf 'external bytes\n' > "$TMPROOT/system/fonts/MiSansL3.otf"
if ofx_restore >/dev/null; then echo "externally modified transaction unexpectedly reverted"; exit 1; fi
[ -s "$journal" ] && [ -f "$TMPROOT/system/fonts/Roboto-Regular.ttf" ]
printf 'fixture-MiSansL3.otf\n' > "$TMPROOT/system/fonts/MiSansL3.otf"
printf 'unrelated\n' > "$TMPROOT/system/fonts/Foreign.ttf"
restored=$(ofx_restore)
case "$restored" in *'"restored":false,"state":"rollback-pending"'*) ;; *) echo "$restored"; exit 1 ;; esac
[ -f "$TMPROOT/system/fonts/Foreign.ttf" ] && [ ! -e "$TMPROOT/system/fonts/Roboto-Regular.ttf" ]
cmp "$journal.good" "$TMPROOT/config/xiaomi-legacy-rollback-pending.tsv"
repeated=$(ofx_restore) && { echo 'pending restore unexpectedly confirmed'; exit 1; }
case "$repeated" in *'"code":"ROLLBACK_VERIFICATION_REQUIRED"'*) ;; *) exit 1 ;; esac
rm -rf "$TMPROOT"

tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT HUP INT TERM
MODDIR="$ROOT/module"
OFX_RUNTIME_DUMP_FILE="$FIXTURE" OFX_XML_MAP_FILES="$ROOT/test/fixtures/xiaomi/k100pm-fonts.xml $ROOT/test/fixtures/xiaomi/k100pm-mi-customization.xml"
ofx_plan > "$tmp"
node - "$tmp" <<'NODE'
const fs = require('node:fs');
const plan = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
if (plan.schema !== 'omnifont.xiaomi-plan.v1' || plan.ok !== true || plan.writable !== false || !Array.isArray(plan.candidates)) throw Error('schema / read-only gate: ' + JSON.stringify(plan));
if (!Array.isArray(plan.xml_families) || !plan.xml_families.some(x => x.lang === 'zh-Hans' && x.role === 'primary' && x.file === 'MiSansVF.ttf')) throw Error('planner did not include parsed XML primary family');
const oem = plan.xml_families.filter(x => x.lang === 'zh-Hans' && x.file === 'MiSansVF.ttf' && x.customization_type === 'new-locale-family');
if (oem.length !== 3 || !oem.every(x => x.operation === 'prepend' && x.role === 'customization-prepend' && x.precedence === 'prepend-before-base')) throw Error('Xiaomi locale prepend provenance/ordering lost: ' + JSON.stringify(oem));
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

# The planner must keep bad XML evidence out, and still emit one complete,
# read-only JSON document with an explicit status.
OFX_XML_MAP_FILES="$TMPROOT/missing-font-config.xml" ofx_plan > "$tmp"
node - "$tmp" <<'NODE'
const fs = require('node:fs');
const plan = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
if (plan.xml_mapping_status !== 'failed') throw Error('failed XML scan was not reported: ' + plan.xml_mapping_status);
if (!Array.isArray(plan.xml_families) || plan.xml_families.length !== 0) throw Error('partial XML output was not discarded');
console.log('Xiaomi XML scanner failure handling tests: PASS');
NODE

# XML source inventory must preserve primary variable family, generic fallback,
# and TTC face indices independently from the runtime FontManager dump.
xml_tmp=$(mktemp)
sh "$ROOT/module/core/xiaomi/xml-map.sh" scan "$ROOT/test/fixtures/xiaomi/k100pm-fonts.xml" > "$xml_tmp"
node - "$xml_tmp" <<'NODE'
const fs = require('node:fs');
const rows = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const primary = rows.filter(x => x.lang === 'zh-Hans' && x.role === 'primary');
const generic = rows.find(x => x.lang === 'zh' && x.role === 'generic-fallback');
const fallback = rows.find(x => x.lang === 'zh-Hans' && x.role === 'fallback');
const traditional = rows.find(x => x.lang === 'zh-Hant,zh-Bopo');
const japanese = rows.find(x => x.lang === 'ja');
const korean = rows.find(x => x.lang === 'ko');
if (primary.length !== 3 || primary.some(x => x.file !== 'MiSansVF.ttf')) throw Error('primary zh-Hans variable family lost: ' + JSON.stringify(primary));
if (primary.map(x => x.weight).join(',') !== '100,400,950') throw Error('variable weights not preserved');
if (!primary.every(x => x.axes === 'wght=' + x.weight)) throw Error('variable axis mapping lost: ' + JSON.stringify(primary));
if (!generic || generic.file !== 'MiSansL3.otf') throw Error('generic zh fallback not distinguished');
if (!fallback || fallback.file !== 'NotoSansCJK-Regular.ttc' || fallback.index !== '2') throw Error('zh-Hans TTC fallback face 2 lost');
if (!traditional || traditional.index !== '3') throw Error('zh-Hant TTC face 3 lost');
if (!japanese || !korean || korean.index !== '1') throw Error('Japanese/Korean fallback lost');
console.log('Xiaomi XML family mapping tests: PASS');
NODE
rm -f "$xml_tmp"

# Xiaomi fonts-modification XML must retain prepend semantics separately from
# ordinary familyset order. This is source provenance, not a runtime merge claim.
sh "$ROOT/module/core/xiaomi/xml-map.sh" scan "$ROOT/test/fixtures/xiaomi/k100pm-mi-customization.xml" > "$xml_tmp"
node - "$xml_tmp" <<'NODE'
const fs = require('node:fs');
const rows = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const zhHans = rows.filter(x => x.lang === 'zh-Hans');
if (zhHans.length !== 3 || !zhHans.every(x => x.customization_type === 'new-locale-family' && x.operation === 'prepend' && x.precedence === 'prepend-before-base' && x.role === 'customization-prepend')) throw Error('OEM zh-Hans prepend metadata missing: ' + JSON.stringify(zhHans));
const zhHant = rows.find(x => x.lang === 'zh-Hant,zh-Bopo');
if (!zhHant || zhHant.operation !== 'prepend' || zhHant.file !== 'MiSansTCVF.ttf') throw Error('OEM zh-Hant customization missing');
console.log('Xiaomi OEM locale customization tests: PASS');
NODE
rm -f "$xml_tmp"
node "$ROOT/test/xiaomi-xml-map.cjs"
