#!/system/bin/sh
set -eu
ROOT=${0%/*}/..
. "$ROOT/module/core/v4/boot-probe.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
OFV4_PROBE_STATE_DIR="$tmp/state"
OFV4_PROBE_ENABLED_FILE="$OFV4_PROBE_STATE_DIR/boot-probe.enabled"
OFV4_PROBE_LOG="$OFV4_PROBE_STATE_DIR/boot-probe.jsonl"
export OFV4_PROBE_STATE_DIR OFV4_PROBE_ENABLED_FILE OFV4_PROBE_LOG
OFV4_PROBE_GUARD_STATE_PATH="$tmp/boot-state"
export OFV4_PROBE_GUARD_STATE_PATH
# Disabled by default: a lifecycle invocation must not create state or logs.
ofv4_probe_record post-fs-data-entry
[ ! -e "$OFV4_PROBE_LOG" ]
[ ! -e "$OFV4_PROBE_ENABLED_FILE" ]
# Explicit opt-in creates a private state directory and enables event capture.
ofv4_probe_enable >/dev/null
[ -f "$OFV4_PROBE_ENABLED_FILE" ]
printf 'phase=mounted\nboot_id=test-boot\n' > "$OFV4_PROBE_GUARD_STATE_PATH"
ofv4_probe_record 'test-"quoted"\path' 'detail-"quoted"\value'
[ -s "$OFV4_PROBE_LOG" ]
ofv4_probe_report > "$tmp/report.jsonl"
cmp -s "$OFV4_PROBE_LOG" "$tmp/report.jsonl"
node - "$OFV4_PROBE_LOG" <<'NODE'
const fs=require('node:fs');
const lines=fs.readFileSync(process.argv[2],'utf8').trim().split('\n');
if(lines.length!==1) throw Error('expected exactly one event');
const d=JSON.parse(lines[0]);
if(d.schema!=='omnifont.boot-probe.v1'||d.event!=='test-"quoted"\\path') throw Error('schema/event');
if(d.detail!=='detail-"quoted"\\value'||d.boot_guard_phase!=='mounted') throw Error('guard correlation');
for(const k of ['detail','boot_guard_phase','epoch','uptime_seconds','boot_id','mount_namespace','manager_hint','font_mountpoints']) {
  if(!(k in d)) throw Error('missing '+k);
}
NODE
ofv4_probe_disable >/dev/null
ofv4_probe_record must-not-be-recorded
[ "$(wc -l < "$OFV4_PROBE_LOG" | tr -d ' ')" = 1 ]
ofv4_probe_status | grep -q 'enabled=false'
ofv4_probe_clear >/dev/null
[ ! -e "$OFV4_PROBE_LOG" ]
[ ! -e "$OFV4_PROBE_LOG.1" ]
echo "v4 boot probe tests: PASS"
