#!/system/bin/sh
set -eu
ROOT=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
bundle=$(sh "$ROOT/module/bin/omni.sh" profile-bundle)
node - "$bundle" <<'NODE'
const data = JSON.parse(process.argv[2]);
if (data.schema !== 'omnifont.profile-bundle.v1' || data.read_only !== true) throw Error('profile bundle schema/read-only mismatch');
if (!data.configuration_dump || data.configuration_dump.schema !== 'omnifont.profile-dump.v1') throw Error('configuration dump missing');
console.log('runtime profile bundle integration: PASS');
NODE
runtime=$(sh "$ROOT/module/bin/omni.sh" runtime-font-config)
node - "$runtime" <<'NODE'
const data = JSON.parse(process.argv[2]);
if (data.schema !== 'omnifont.runtime-font-config.v1' || data.read_only !== true) throw Error('runtime font config schema/read-only mismatch');
if (!['unavailable', 'service-config-observed'].includes(data.status)) throw Error('unexpected runtime dump status');
if (data.truncated !== false && data.truncated !== true) throw Error('truncation flag missing');
if (data.status === 'service-config-observed' && typeof data.text !== 'string') throw Error('runtime dump text missing');
console.log('compact runtime font config integration: PASS');
NODE
