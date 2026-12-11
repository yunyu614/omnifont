#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/proc/self/ns" "$TMP/proc/1234/ns" "$TMP/proc/1234/root/system/fonts" "$TMP/proc/1234/root/product/fonts" "$TMP/module/core" "$TMP/module/system/fonts"
ln -s "$ROOT/module/core/xiaomi" "$TMP/module/core/xiaomi"
ln -s 'mnt:[1]' "$TMP/proc/self/ns/mnt"
ln -s 'mnt:[2]' "$TMP/proc/1234/ns/mnt"
printf '1 0 0:1 / /system rw,relatime - ext4 /dev/block/system rw\n2 1 0:2 /fonts /product/fonts rw,relatime - ext4 /dev/block/product rw\n3 1 0:3 / /system/fonts rw,relatime - overlay overlay rw\n' > "$TMP/proc/1234/mountinfo"
printf 'system-server-view\n' > "$TMP/proc/1234/root/system/fonts/Roboto-Regular.ttf"
printf 'other-view\n' > "$TMP/proc/1234/root/system/fonts/MiSansL3.otf"
printf 'payload\n' > "$TMP/module/system/fonts/Roboto-Regular.ttf"
printf 'system-server-vf\n' > "$TMP/proc/1234/root/product/fonts/MiSansVF.ttf"
ln -s /product/fonts/MiSansVF.ttf "$TMP/proc/1234/root/system/fonts/MiSansVF.ttf"
printf 'different-vf-payload\n' > "$TMP/module/system/fonts/MiSansVF.ttf"
MODDIR="$TMP/module" OFX_PROC_ROOT="$TMP/proc" OFX_SYSTEM_SERVER_PID=1234 sh "$ROOT/module/core/xiaomi/mount-visibility.sh" > "$TMP/out.json"
OFX_PROC_ROOT="$TMP/proc" OFX_SYSTEM_SERVER_PID=1234 sh "$ROOT/module/bin/omni.sh" xiaomi-mount-visibility > "$TMP/bridge.json"
node - "$TMP/bridge.json" <<'NODE'
const fs=require('node:fs');
const x=JSON.parse(fs.readFileSync(process.argv[2],'utf8'));
if(x.schema!=='omnifont.system-server-mount-evidence.v1' || x.status!=='observed') throw Error('omni bridge did not expose mount evidence');
NODE
node - "$TMP/out.json" <<'NODE'
const fs=require('node:fs');
const x=JSON.parse(fs.readFileSync(process.argv[2],'utf8'));
if(x.status!=='observed') throw Error('probe did not observe process');
if(x.same_mount_namespace!==false) throw Error('namespace mismatch was not detected');
if(x.server_font_root_access!=='readable') throw Error('server font root access state missing');
if(!x.mountinfo_entries || !x.mountinfo_entries.some(s=>s.includes('/product/fonts'))) throw Error('raw mountinfo entries missing');
const r=x.font_files.find(f=>f.name==='Roboto-Regular.ttf');
if(!r || !r.server_visible || r.payload_matches_server_view) throw Error('different server view/payload not distinguished');
const vf=x.font_files.find(f=>f.name==='MiSansVF.ttf');
if(!vf || !vf.server_visible || vf.payload_matches_server_view || vf.symlink_target!=='/product/fonts/MiSansVF.ttf') throw Error('MiSansVF symlink target not checked');
NODE
cp "$TMP/proc/1234/root/system/fonts/Roboto-Regular.ttf" "$TMP/module/system/fonts/Roboto-Regular.ttf"
cp "$TMP/proc/1234/root/product/fonts/MiSansVF.ttf" "$TMP/module/system/fonts/MiSansVF.ttf"
MODDIR="$TMP/module" OFX_PROC_ROOT="$TMP/proc" OFX_SYSTEM_SERVER_PID=1234 sh "$ROOT/module/core/xiaomi/mount-visibility.sh" > "$TMP/out.json"
node - "$TMP/out.json" <<'NODE'
const fs=require('node:fs');
const x=JSON.parse(fs.readFileSync(process.argv[2],'utf8'));
const r=x.font_files.find(f=>f.name==='Roboto-Regular.ttf');
if(!r || !r.payload_matches_server_view) throw Error('matching payload evidence was not detected');
const vf=x.font_files.find(f=>f.name==='MiSansVF.ttf');
if(!vf || !vf.payload_matches_server_view) throw Error('matching MiSansVF payload evidence was not detected');
console.log('system_server mount visibility probe tests: PASS');
NODE
