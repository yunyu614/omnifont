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
# A runtime snapshot is captured only after explicit opt-in and is bounded
# to sans-serif plus Chinese fallback families (not every ROM font family).
mkdir -p "$tmp/fakebin"
cat > "$tmp/fakebin/cmd" <<'SH'
#!/bin/sh
[ "$1" = font ] && [ "$2" = dump ] || exit 2
cat "$OFV4_PROBE_FONT_FIXTURE"
SH
chmod 0755 "$tmp/fakebin/cmd"
cat > "$tmp/font-dump.txt" <<'DUMP'
Named Family (sans-serif)
  Family
    style = FontStyle {weight=400, slant=0}, path = /data/fonts/files/Roboto-Regular.ttf
      Font is updated from /system/fonts/Roboto-Regular.ttf
Named Family (serif)
  Family
    style = FontStyle {weight=400, slant=0}, path = /system/fonts/NotoSerif-Regular.ttf
Dump Fallback Families
  Fallback Family [0]: lang="zh"
    style = FontStyle {weight=400, slant=0}, path = /system/fonts/MiSansL3.otf
  Fallback Family [1]: lang="zh-Hans"
    style = FontStyle {weight=400, slant=0}, path = /system/fonts/NotoSansCJK-Regular.ttc, index = 2
  Fallback Family [2]: lang="ja"
    style = FontStyle {weight=400, slant=0}, path = /system/fonts/NotoSansCJK-Regular.ttc, index = 0
DUMP
OFV4_PROBE_FONT_FIXTURE="$tmp/font-dump.txt"
export OFV4_PROBE_FONT_FIXTURE
PATH="$tmp/fakebin:$PATH"
export PATH
ofv4_probe_font_snapshot post-mount
node - "$OFV4_PROBE_LOG" <<'NODE'
const fs=require('node:fs');
const rows=fs.readFileSync(process.argv[2],'utf8').trim().split('\n').map(x=>JSON.parse(x));
const row=rows.find(x=>x.event==='runtime-font-snapshot-post-mount');
if(!row) throw Error('runtime snapshot event missing');
if(!row.detail.includes('runtime_status=observed')) throw Error('runtime snapshot not observed: '+row.detail);
if(!row.detail.includes('/data/fonts/files/Roboto-Regular.ttf')) throw Error('named sans-serif path missing');
if(!row.detail.includes('lang="zh-Hans"')) throw Error('zh-Hans fallback missing');
if(row.detail.includes('lang="ja"')) throw Error('unrelated Japanese fallback leaked into snapshot');
if(!row.detail.includes('summary_cksum=')) throw Error('snapshot checksum missing');
NODE
# A failed or timed-out service query is recorded as unavailable, never success.
cat > "$tmp/fakebin/cmd" <<'SH'
#!/bin/sh
exit 7
SH
chmod 0755 "$tmp/fakebin/cmd"
ofv4_probe_font_snapshot service-fail
node - "$OFV4_PROBE_LOG" <<'NODE'
const fs=require('node:fs');
const rows=fs.readFileSync(process.argv[2],'utf8').trim().split('\n').map(x=>JSON.parse(x));
const row=rows.find(x=>x.event==='runtime-font-snapshot-service-fail');
if(!row || !row.detail.includes('runtime_status=timeout-or-command-failed')) throw Error('failed command must be marked unavailable');
if(!row.detail.includes('exit_code=7')) throw Error('failed command exit code missing');
NODE
# Xiaomi runtime overlay evidence compares active system paths with the
# checksums persisted by the apply transaction. This is read-only.
MODDIR="$tmp/module"
OFV4_PROBE_MODULE_DIR="$tmp/module"
OFV4_PROBE_SYSTEM_FONTS_DIR="$tmp/system/fonts"
export MODDIR OFV4_PROBE_MODULE_DIR OFV4_PROBE_SYSTEM_FONTS_DIR
mkdir -p "$MODDIR/config" "$OFV4_PROBE_SYSTEM_FONTS_DIR"
printf 'latin-payload' > "$OFV4_PROBE_SYSTEM_FONTS_DIR/Roboto-Regular.ttf"
printf 'cjk-payload' > "$OFV4_PROBE_SYSTEM_FONTS_DIR/MiSansL3.otf"
printf 'ttc-payload' > "$OFV4_PROBE_SYSTEM_FONTS_DIR/NotoSansCJK-Regular.ttc"
{
  echo "hash_latin=$(cksum "$OFV4_PROBE_SYSTEM_FONTS_DIR/Roboto-Regular.ttf" | awk '{print $1 ":" $2}')"
  echo "hash_cjk=$(cksum "$OFV4_PROBE_SYSTEM_FONTS_DIR/MiSansL3.otf" | awk '{print $1 ":" $2}')"
  echo "hash_ttc=$(cksum "$OFV4_PROBE_SYSTEM_FONTS_DIR/NotoSansCJK-Regular.ttc" | awk '{print $1 ":" $2}')"
} > "$MODDIR/config/xiaomi-runtime-overlay.state"
_evidence=$(ofv4_probe_overlay_evidence)
case "$_evidence" in *'Roboto-Regular.ttf:match'*'MiSansL3.otf:match'*'NotoSansCJK-Regular.ttc:match'*) ;; *) echo "overlay checksum match failed: $_evidence"; exit 1 ;; esac
printf 'tampered' > "$OFV4_PROBE_SYSTEM_FONTS_DIR/MiSansL3.otf"
_evidence=$(ofv4_probe_overlay_evidence)
case "$_evidence" in *'MiSansL3.otf:mismatch'*) ;; *) echo "overlay checksum mismatch not detected: $_evidence"; exit 1 ;; esac
ofv4_probe_status_json > "$tmp/status.json"
ofv4_probe_report_json > "$tmp/report.json"
node - "$tmp/status.json" "$tmp/report.json" <<'NODE'
const fs=require('node:fs');
const status=JSON.parse(fs.readFileSync(process.argv[2],'utf8'));
const report=JSON.parse(fs.readFileSync(process.argv[3],'utf8'));
if(status.schema!=='omnifont.boot-probe-status.v1'||status.enabled!==true||status.records!==3) throw Error('probe status JSON');
if(report.schema!=='omnifont.boot-probe-report.v1'||report.enabled!==true||report.events.length!==3) throw Error('probe report JSON');
NODE
ofv4_probe_disable >/dev/null
ofv4_probe_record must-not-be-recorded
[ "$(wc -l < "$OFV4_PROBE_LOG" | tr -d ' ')" = 3 ]
ofv4_probe_status | grep -q 'enabled=false'
ofv4_probe_clear >/dev/null
[ ! -e "$OFV4_PROBE_LOG" ]
[ ! -e "$OFV4_PROBE_LOG.1" ]
echo "v4 boot probe tests: PASS"
