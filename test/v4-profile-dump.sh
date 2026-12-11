#!/system/bin/sh
set -eu
ROOT=${0%/*}/..
. "$ROOT/module/core/v4/profile-inspect.sh"
. "$ROOT/module/core/v4/profile-report.sh"
. "$ROOT/module/core/v4/boot-evidence.sh"
. "$ROOT/module/core/v4/profile-dump.sh"
tmp=$(mktemp)
fixture=$(mktemp -d)
trap 'rm -f "$tmp"; rm -rf "$fixture"' EXIT HUP INT TERM
printf '<familyset>\n  <family name="A&amp;B"><font>R.ttf</font></family>\n</familyset>\n' > "$fixture/fonts.xml"
printf 'Named Family (sans-serif)\n  Family\n    style = FontStyle {weight=400, slant=0}, path = /data/fonts/files/Roboto-Regular.ttf\n' > "$fixture/runtime-font-dump.txt"
OFV4_RUNTIME_FONT_DUMP_PATH="$fixture/runtime-font-dump.txt"
# profile-bundle uses the generic candidate list, not the Xiaomi plan inventory.
for source in /product/etc/mi_fonts_customization.xml /system_ext/etc/hyper_fonts.xml /system_ext/etc/hyper_font_fallback.xml; do
    case " $OFV4_CONFIG_CANDIDATES " in
        *" $source "*) ;;
        *) printf 'missing HyperOS profile-bundle candidate: %s\n' "$source" >&2; exit 1 ;;
    esac
done
OFV4_FONT_CONFIGS="$fixture/fonts.xml"
ofv4_profile_dump_json > "$tmp"
node - "$tmp" "$fixture/fonts.xml" <<'NODE'
const fs = require('node:fs');
const data = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const original = fs.readFileSync(process.argv[3], 'utf8');
if (data.schema !== 'omnifont.profile-dump.v1' || data.read_only !== true) throw Error('dump schema');
if (data.sources.length !== 1 || data.sources[0].status !== 'included') throw Error('included source');
if (data.sources[0].xml !== original) throw Error('XML content roundtrip');
if (!/^[a-f0-9]{64}$/.test(data.sources[0].sha256)) throw Error('source hash');
if (data.included_bytes !== Buffer.byteLength(original)) throw Error('included byte accounting');
if (data.runtime_font_config.status !== 'service-config-observed') throw Error('runtime dump status');
if (!data.runtime_font_config.text.includes('/data/fonts/files/Roboto-Regular.ttf')) throw Error('runtime dump content');
if (!data.runtime_font_config.text.includes('\n')) throw Error('runtime dump line separators');
console.log('v4 profile dump XML/runtime snapshot roundtrip: PASS');
NODE
printf '<familyset><family name="NoFinalNewline"/></familyset>' > "$fixture/no-final-newline.xml"
OFV4_FONT_CONFIGS="$fixture/no-final-newline.xml"
ofv4_profile_dump_json > "$tmp"
node - "$tmp" "$fixture/no-final-newline.xml" <<'NODE'
const fs = require('node:fs');
const data = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
if (data.sources[0].xml !== fs.readFileSync(process.argv[3], 'utf8')) throw Error('no-final-newline roundtrip');
console.log('v4 profile dump no-final-newline roundtrip: PASS');
NODE
printf '1234567' > "$fixture/one.xml"
printf 'abcdefg' > "$fixture/two.xml"
OFV4_FONT_CONFIGS="$fixture/one.xml;$fixture/two.xml"
OFV4_PROFILE_DUMP_MAX_FILE_BYTES=20
OFV4_PROFILE_DUMP_MAX_TOTAL_BYTES=10
ofv4_profile_dump_json > "$tmp"
node - "$tmp" <<'NODE'
const fs = require('node:fs');
const data = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
if (data.sources[0].status !== 'included') throw Error('first source should fit');
if (data.sources[1].status !== 'total-limit' || data.sources[1].xml !== null) throw Error('total size cap');
if (data.included_bytes !== 7) throw Error('total cap accounting');
console.log('v4 profile dump size limits: PASS');
NODE
OFV4_FONT_CONFIGS="$fixture/one.xml"
OFV4_PROFILE_DUMP_MAX_FILE_BYTES=5
OFV4_PROFILE_DUMP_MAX_TOTAL_BYTES=100
ofv4_profile_dump_json > "$tmp"
node - "$tmp" <<'NODE'
const fs = require('node:fs');
const data = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
if (data.sources[0].status !== 'too-large' || data.sources[0].xml !== null) throw Error('per-file size cap');
if (data.included_bytes !== 0) throw Error('oversized file accounting');
console.log('v4 profile dump per-file cap: PASS');
NODE

OFV4_FONT_CONFIGS="$fixture/fonts.xml"
OFV4_FONT_CONFIG_HASHES="$fixture/fonts.xml=testhash"
OFV4_FONT_DIRS=''
OFV4_BUILD_MANUFACTURER='Test'
OFV4_BUILD_DEVICE='fixture'
OFV4_BUILD_INCREMENTAL='fixture-build'
OFV4_ANDROID_RELEASE='17'
OFV4_ANDROID_SDK='36'
OFV4_MANAGER='test-manager'
OFV4_MANAGER_CONFIDENCE='high'
OFV4_MOUNT_PROVIDER='unknown'
OFV4_HAS_SYSTEM_OVERLAY='unknown'
OFV4_METAMODULE='none'
OFV4_ROM='test-rom'
OFV4_ROM_VERSION='test'
OFV4_ROM_CONFIDENCE='low'
OFV4_ROM_CONFLICT='false'
OFV4_ROM_EVIDENCE='fixture'
OFV4_FINGERPRINT='fixture/fingerprint'
OFV4_PROFILE_DUMP_MAX_FILE_BYTES=4194304
OFV4_PROFILE_DUMP_MAX_TOTAL_BYTES=12582912
ofv4_profile_bundle_json > "$tmp"
node - "$tmp" "$fixture/fonts.xml" <<'NODE'
const fs = require('node:fs');
const data = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
if (data.schema !== 'omnifont.profile-bundle.v1' || data.read_only !== true) throw Error('bundle schema');
if (data.profile.schema !== 'omnifont.profile-report.v1') throw Error('embedded profile report');
if (data.configuration_dump.schema !== 'omnifont.profile-dump.v1') throw Error('embedded config dump');
if (data.configuration_dump.sources[0].xml !== fs.readFileSync(process.argv[3], 'utf8')) throw Error('bundle XML');
console.log('v4 profile bundle integration: PASS');
NODE
