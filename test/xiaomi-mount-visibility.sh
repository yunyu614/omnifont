#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/proc/self/ns" "$TMP/proc/1234/ns" "$TMP/proc/1234/root/system/fonts" "$TMP/proc/1234/root/product/fonts" "$TMP/module/core" "$TMP/module/system/fonts"
ln -s "$ROOT/module/core/xiaomi" "$TMP/module/core/xiaomi"
mkdir -p "$TMP/proc/sys/kernel/random"
printf '12345678-1234-1234-1234-123456789abc\n' > "$TMP/proc/sys/kernel/random/boot_id"
printf '1234 (system_server) S' > "$TMP/proc/1234/stat"
for field in 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21; do printf ' 0' >> "$TMP/proc/1234/stat"; done
printf ' 77\n' >> "$TMP/proc/1234/stat"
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
if(x.observation_context!=='12345678-1234-1234-1234-123456789abc:1234:77:2') throw Error('missing stable context');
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
mkdir -p "$TMP/proc/1234/root/system/ext-fonts/fonts"
printf 'ancestor-symlink-test\n' > "$TMP/proc/1234/root/system/ext-fonts/fonts/MiSansL3.otf"
ln -s /system/ext-fonts "$TMP/proc/1234/root/system_ext"
mkdir -p "$TMP/module/system/product/fonts" "$TMP/proc/1234/root/data/system/theme/fonts" "$TMP/proc/1234/root/data/system/fonts/theme_webview"
printf 'product-payload\n' > "$TMP/module/system/product/fonts/MiSansVF.ttf"
printf 'theme-original\n' > "$TMP/proc/1234/root/data/system/theme/fonts/Roboto-Regular.ttf"
ln -s /data/system/theme/fonts/Roboto-Regular.ttf "$TMP/proc/1234/root/data/system/fonts/theme_webview/Roboto-Regular.ttf"
ln -s MiSansTCVF.ttf "$TMP/proc/1234/root/product/fonts/MiSansTCVF.ttf"
printf '4 2 0:4 /font /product/fonts/MiSansVF.ttf rw,relatime - ext4 /dev/block/product rw\n' >> "$TMP/proc/1234/mountinfo"
MODDIR="$TMP/module" OFX_PROC_ROOT="$TMP/proc" OFX_SYSTEM_SERVER_PID=1234 sh "$ROOT/module/core/xiaomi/mount-visibility.sh" > "$TMP/out.json"
node - "$TMP/out.json" <<'NODE'
const fs=require('node:fs');
const x=JSON.parse(fs.readFileSync(process.argv[2],'utf8'));
const r=x.font_files.find(f=>f.name==='Roboto-Regular.ttf');
if(!r || !r.payload_matches_server_view) throw Error('matching payload evidence was not detected');
const vf=x.font_files.find(f=>f.name==='MiSansVF.ttf');
if(!vf || !vf.payload_matches_server_view) throw Error('matching MiSansVF payload evidence was not detected');
if(!x.mountinfo_entries.some(s=>s.includes(' /product/fonts/MiSansVF.ttf '))) throw Error('per-file mount evidence was lost');
const part=(p,n)=>x.partition_font_files.find(f=>f.partition===p&&f.name===n);
const product=part('product','MiSansVF.ttf');
if(!product.server_visible || product.payload_matches_server_view || product.server_sha256!==vf.server_sha256) throw Error('product payload was not checked separately from system alias');
const ancestor=part('system_ext','MiSansL3.otf');
if(!ancestor.server_visible||ancestor.canonical_device_path!=='/system/ext-fonts/fonts/MiSansL3.otf') throw Error('absolute ancestor escaped the process root');
const loop=part('product','MiSansTCVF.ttf');
if(loop.server_visible || loop.server_sha256!==null || loop.server_file_status!=='unresolved-link') throw Error('loop incorrectly treated as visible');
const theme=part('theme','Roboto-Regular.ttf'), webview=part('webview','Roboto-Regular.ttf');
if(!theme.server_visible || !webview.server_visible || webview.server_sha256!==theme.server_sha256 || webview.payload_matches_server_view) throw Error('theme/WebView chain not observed separately');
console.log('system_server mount visibility probe tests: PASS');
NODE
