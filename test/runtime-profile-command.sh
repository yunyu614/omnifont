#!/system/bin/sh
set -eu
ROOT=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
out=$(sh "$ROOT/module/bin/omni.sh" profile-bundle)
node - "$out" <<'NODE'
const data = JSON.parse(process.argv[2]);
if (data.schema !== 'omnifont.profile-bundle.v1') throw Error('profile bundle schema mismatch');
if (data.read_only !== true) throw Error('profile bundle must be read-only');
if (!data.configuration_dump || data.configuration_dump.schema !== 'omnifont.profile-dump.v1') {
  throw Error('configuration dump missing');
}
const runtime = data.configuration_dump.runtime_font_config;
if (!runtime || !['unavailable', 'service-config-observed'].includes(runtime.status)) {
  throw Error('unexpected runtime dump status');
}
if (runtime.truncated !== false && runtime.truncated !== true) throw Error('truncation flag missing');
console.log('runtime profile command integration: PASS');
NODE
