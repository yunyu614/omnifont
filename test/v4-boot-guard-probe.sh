#!/system/bin/sh
set -eu
ROOT=${0%/*}/..
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mod="$tmp/module"
mkdir -p "$mod/core/v4" "$mod/config" "$mod/engine" "$mod/mount/backend" "$tmp/probe"
cp "$ROOT/module/core/v4/boot-probe.sh" "$mod/core/v4/boot-probe.sh"
: > "$mod/config/current"
: > "$mod/config/mount-txn"
cat > "$mod/engine/detector.sh" <<'SH'
#!/system/bin/sh
[ "${1:-}" = boot-mode ] && echo normal
SH
cat > "$mod/mount/backend/magic_mount.sh" <<'SH'
#!/system/bin/sh
[ "${1:-}" = verify ] && echo '{"ok":true,"verified":1}'
SH
chmod 0755 "$mod/engine/detector.sh" "$mod/mount/backend/magic_mount.sh"
touch "$tmp/probe/boot-probe.enabled"
export OFV4_PROBE_STATE_DIR="$tmp/probe"
MODDIR="$mod" sh "$ROOT/module/engine/boot-guard.sh" start
grep -q '^phase=booting$' "$mod/config/boot-state"
MODDIR="$mod" sh "$ROOT/module/engine/boot-guard.sh" verify
grep -q '^phase=mounted$' "$mod/config/boot-state"
node - "$tmp/probe/boot-probe.jsonl" <<'NODE'
const fs=require('node:fs');
const rows=fs.readFileSync(process.argv[2],'utf8').trim().split('\n').map(x=>JSON.parse(x));
const start=rows.find(x=>x.event==='boot-guard-start');
const phase=rows.find(x=>x.event==='boot-guard-phase-mounted');
const verify=rows.find(x=>x.event==='boot-guard-verify-passed');
if(!start||start.boot_guard_phase!=='booting') throw Error('missing boot-guard start event');
if(!phase||phase.boot_guard_phase!=='mounted') throw Error('missing mounted phase event');
if(!verify||verify.boot_guard_phase!=='mounted') throw Error('missing verify passed event');
if(verify.detail.indexOf('magic_mount:')!==0) throw Error('verify detail not correlated');
NODE
echo "v4 boot guard probe integration: PASS"
