#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
cat > "$TMP/getprop" <<'EOF'
#!/bin/sh
[ "$1" = ro.build.fingerprint ] && printf 'fixture/hyperos\n'
EOF
export OFX_PROC_ROOT="$TMP/proc" OFX_SYSTEM_SERVER_PID=4321
mkdir -p "$OFX_PROC_ROOT/sys/kernel/random" "$OFX_PROC_ROOT/4321/ns"
printf '12345678-1234-1234-1234-123456789abc\n' > "$OFX_PROC_ROOT/sys/kernel/random/boot_id"
ln -s 'mnt:[19]' "$OFX_PROC_ROOT/4321/ns/mnt"
printf '4321 (system_server) S' > "$OFX_PROC_ROOT/4321/stat"
for field in 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21; do printf ' 0' >> "$OFX_PROC_ROOT/4321/stat"; done
printf ' 77\n' >> "$OFX_PROC_ROOT/4321/stat"
cat > "$TMP/cmd" <<'EOF'
#!/bin/sh
case "$*" in
 'font status') printf 'Version 1\n' ;;
 'font dump') printf 'Named Family List\n  Named Family (sans-serif)\n' ;;
 'font dump sans-serif')
   case "$MOCK" in
     observed) printf 'Family: langTag = zh-Hans-CN\n  /product/fonts/MiSansVF.ttf\n' ;;
     failed) printf 'unexpected partial output\n'; exit 5 ;;
     empty) : ;;
     oversized) head -c 1048577 /dev/zero | tr '\000' x ;;
     raced) sed 's/77$/78/' "$OFX_PROC_ROOT/4321/stat" > "$OFX_PROC_ROOT/4321/next"; mv "$OFX_PROC_ROOT/4321/next" "$OFX_PROC_ROOT/4321/stat"; printf 'Family: langTag = zh-Hans-CN\n  /product/fonts/MiSansVF.ttf\n' ;;
   esac ;;
 *) exit 99 ;;
esac
EOF
chmod +x "$TMP/cmd" "$TMP/getprop"
for flavor in observed failed empty oversized raced; do
  PATH="$TMP:$PATH" MOCK="$flavor" sh "$ROOT/module/bin/omni.sh" xiaomi-runtime-snapshot > "$TMP/$flavor.json"
done
node - "$TMP" <<'NODE'
const fs=require('node:fs');
for(const [flavor,status] of [['observed','observed'],['failed','command-failed'],['empty','empty'],['oversized','too-large'],['raced','observed']]){
  const x=JSON.parse(fs.readFileSync(`${process.argv[2]}/${flavor}.json`,'utf8'));
  if(!x.read_only||x.glyph_selection_verified!==false||x.build_fingerprint!=='fixture/hyperos'||!x.captured_at)throw Error('snapshot provenance');
  const expectedContext=flavor==='raced'?null:'12345678-1234-1234-1234-123456789abc:4321:77:19';
  if(x.observation_context!==expectedContext) throw Error(`context: ${flavor}`);
  const [updates, config, chain]=x.probes;
  if(updates.status!=='observed'||config.status!=='observed'||!config.text.includes('\n  Named Family'))throw Error('other probes');
  if(chain.status!==status||chain.probe!=='named-fallback-chain'||(status==='observed'?!chain.text.includes('/product/fonts/MiSansVF.ttf'):chain.text!==null))throw Error(`chain: ${flavor} ${status} ${chain.status}`);
}
console.log('read-only Xiaomi runtime snapshot tests: PASS');
NODE
