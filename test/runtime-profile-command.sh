#!/system/bin/sh
set -eu
ROOT=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
capture=$(mktemp)
trap 'rm -f "$capture"' EXIT HUP INT TERM
sh "$ROOT/module/bin/omni.sh" profile-bundle > "$capture"
node - "$capture" <<'NODE'
const data = JSON.parse(require('node:fs').readFileSync(process.argv[2], 'utf8'));
if (data.schema !== 'omnifont.profile-bundle.v1' || data.read_only !== true) throw Error('profile bundle schema/read-only mismatch');
if (!data.configuration_dump || data.configuration_dump.schema !== 'omnifont.profile-dump.v1') throw Error('configuration dump missing');
console.log('runtime profile bundle integration: PASS');
NODE
sh "$ROOT/module/bin/omni.sh" runtime-font-config > "$capture"
node - "$capture" <<'NODE'
const data = JSON.parse(require('node:fs').readFileSync(process.argv[2], 'utf8'));
if (data.schema !== 'omnifont.runtime-font-config.v1' || data.read_only !== true) throw Error('runtime font config schema/read-only mismatch');
if (!['unavailable', 'service-config-observed'].includes(data.status)) throw Error('unexpected runtime dump status');
if (data.truncated !== false && data.truncated !== true) throw Error('truncation flag missing');
if (data.status === 'service-config-observed' && typeof data.text !== 'string') throw Error('runtime dump text missing');
console.log('compact runtime font config integration: PASS');
NODE
