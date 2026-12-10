#!/system/bin/sh
set -eu
ROOT=${0%/*}/..
. "$ROOT/module/core/v4/profile-report.sh"
. "$ROOT/module/core/v4/boot-evidence.sh"
OFV4_BUILD_MANUFACTURER='Xiaomi "Test"'
OFV4_BUILD_DEVICE='device\name'
OFV4_BUILD_INCREMENTAL='build-1'
OFV4_ANDROID_RELEASE='17'
OFV4_ANDROID_SDK='36'
OFV4_MANAGER='kernelsu'
OFV4_MANAGER_CONFIDENCE='high'
OFV4_MOUNT_PROVIDER='unknown'
OFV4_HAS_SYSTEM_OVERLAY='unknown'
OFV4_METAMODULE='/data/adb/modules/meta-overlayfs'
OFV4_PROVIDER_ID='meta-overlayfs'
OFV4_PROVIDER_DECLARED_ID='meta-overlayfs'
OFV4_PROVIDER_NAME='Meta OverlayFS'
OFV4_PROVIDER_VERSION='2.0.1'
OFV4_PROVIDER_VERSION_CODE='201'
OFV4_PROVIDER_VALIDATION='metadata-confirmed'
OFV4_PROVIDER_ACTIVE='unknown'
OFV4_PROVIDER_DISABLED='false'
OFV4_PROVIDER_SKIP_MOUNT='false'
OFV4_PROVIDER_REMOVE_PENDING='false'
OFV4_PROVIDER_MOUNT_OBSERVED='unknown'
OFV4_PROVIDER_EVIDENCE='active-link;module-prop'
OFV4_ROM='hyperos'
OFV4_ROM_VERSION='OS-test'
OFV4_ROM_CONFIDENCE='low'
OFV4_ROM_CONFLICT='false'
OFV4_ROM_EVIDENCE='ro.mi.os.version.name;ro.product.mod_device'
OFV4_FINGERPRINT='test/fingerprint'
OFV4_MIUI_VERSION_CODE=''
OFV4_MIUI_VERSION_NAME=''
OFV4_HYPEROS_VERSION_NAME='OS-test'
OFV4_MI_DEVICE_MOD='test_global'
OFV4_FONT_CONFIGS='/system/etc/fonts.xml;/product/etc/fonts_customization.xml'
OFV4_FONT_CONFIG_HASHES='/system/etc/fonts.xml=abc123;/product/etc/fonts_customization.xml=def456'
OFV4_FONT_DIRS='/system/fonts;/product/fonts'
OFV4_FONT_LINKS='/system/fonts/A.ttf -> /product/fonts/A.ttf'
OFV4_MOUNTINFO='mount "test"'
OFV4_MOUNTINFO_STATUS='filtered-target-relevant'
OFV4_MOUNT_NAMESPACE='mnt:[12345]'
tmp=$(mktemp)
fixture=$(mktemp -d)
trap 'rm -f "$tmp"; rm -rf "$fixture"' EXIT HUP INT TERM
mkdir -p "$fixture/fonts"
printf 'fake-font-bytes' > "$fixture/fonts/Fixture-Regular.ttf"
ln -s Fixture-Regular.ttf "$fixture/fonts/Fixture-Link.ttf"
ln -s Missing-Target.ttf "$fixture/fonts/Fixture-Dangling.ttf"
printf 'not a font' > "$fixture/fonts/README.txt"
OFV4_FONT_DIRS="$fixture/fonts"
ofv4_profile_report_json > "$tmp"
node - "$tmp" <<'NODE'
const fs = require('node:fs');
const data = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
if (data.schema !== 'omnifont.profile-report.v1' || data.read_only !== true) throw Error('schema/read-only');
if (data.device.manufacturer !== 'Xiaomi "Test"') throw Error('JSON quote escaping');
if (data.device.device !== 'device\\name') throw Error('JSON backslash escaping');
if (data.rom.evidence.length !== 2) throw Error('ROM evidence array');
if (data.manager.provider_id !== 'meta-overlayfs' || data.manager.provider_declared_id !== 'meta-overlayfs') throw Error('provider identity');
if (data.mountinfo_status !== 'filtered-target-relevant') throw Error('mountinfo capture status');
if (data.mount_namespace !== 'mnt:[12345]') throw Error('mount namespace metadata');
if (data.manager.provider_validation !== 'metadata-confirmed' || data.manager.provider_active !== 'unknown') throw Error('provider validation state');
if (data.manager.provider_remove_pending !== 'false' || data.manager.provider_mount_observed !== 'unknown') throw Error('provider lifecycle/evidence state');
if (data.font_configs.length !== 2 || data.font_configs[1].sha256 !== 'def456') throw Error('config provenance');
if (data.font_directories.length !== 1) throw Error('font directory array');
if (!data.boot_evidence || data.boot_evidence.schema !== 'omnifont.boot-evidence.v1') throw Error('boot evidence integration');
if (data.boot_evidence.lifecycle_model_status !== 'documented-sequence-only-not-execution-proof') throw Error('boot evidence limitation');
if (!Array.isArray(data.font_inventory) || data.font_inventory.length !== 3) throw Error('font inventory filtering');
const regular = data.font_inventory.find(x => x.basename === 'Fixture-Regular.ttf');
const link = data.font_inventory.find(x => x.basename === 'Fixture-Link.ttf');
if (!regular || regular.is_symlink !== false || regular.size_bytes !== 15 || regular.exists !== true) throw Error('regular font metadata');
if (!link || link.is_symlink !== true || link.size_bytes !== 15) throw Error('symlink font metadata');
if (typeof link.resolved_path !== 'string' || !link.resolved_path.endsWith('/Fixture-Regular.ttf')) throw Error('resolved symlink target');
const dangling = data.font_inventory.find(x => x.basename === 'Fixture-Dangling.ttf');
if (!dangling || dangling.exists !== false || dangling.is_symlink !== true) throw Error('dangling symlink metadata');
console.log('v4 profile report JSON tests: PASS');
NODE
