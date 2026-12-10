#!/system/bin/sh
set -eu
ROOT=${0%/*}/..
. "$ROOT/module/core/v4/profile-inspect.sh"
. "$ROOT/module/core/v4/profile-report.sh"
. "$ROOT/module/core/v4/profile-dump.sh"
tmp=$(mktemp)
fixture=$(mktemp -d)
trap 'rm -f "$tmp"; rm -rf "$fixture"' EXIT HUP INT TERM
printf '<familyset>\n  <family name="A&amp;B"><font>R.ttf</font></family>\n</familyset>\n' > "$fixture/fonts.xml"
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
console.log('v4 profile dump XML roundtrip: PASS');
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
