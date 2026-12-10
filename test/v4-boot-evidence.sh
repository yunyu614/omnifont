#!/system/bin/sh
set -eu
ROOT=${0%/*}/..
. "$ROOT/module/core/v4/profile-report.sh"
. "$ROOT/module/core/v4/boot-evidence.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
printf '123.456 78.900\n' > "$tmp/uptime"
printf '00000000-1111-2222-3333-444444444444\n' > "$tmp/boot_id"
ln -s 'mnt:[98765]' "$tmp/ns"
OFV4_UPTIME_PATH="$tmp/uptime"
OFV4_BOOT_ID_PATH="$tmp/boot_id"
OFV4_MOUNT_NAMESPACE_PATH="$tmp/ns"
OFV4_MANAGER=kernelsu
OFV4_MOUNTINFO_STATUS=filtered-target-relevant
OFV4_METAMODULE=/data/adb/modules/meta-overlayfs
export OFV4_UPTIME_PATH OFV4_BOOT_ID_PATH OFV4_MOUNT_NAMESPACE_PATH
getprop() {
    case "$1" in
      sys.boot_completed) printf '1' ;;
      dev.bootcomplete) printf '1' ;;
      init.svc.bootanim) printf 'stopped' ;;
      ro.boot.bootreason) printf 'reboot' ;;
      ro.bootmode) printf 'normal' ;;
      ro.build.version.sdk) printf '36' ;;
      *) printf '' ;;
    esac
}
ofv4_boot_evidence_json > "$tmp/evidence.json"
node - "$tmp/evidence.json" <<'NODE'
const fs = require('node:fs');
const d = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
if (d.schema !== 'omnifont.boot-evidence.v1' || d.read_only !== true) throw Error('schema/read-only');
if (d.manager !== 'kernelsu' || d.phase_estimate !== 'boot-completed-property-observed') throw Error('manager/phase');
if (d.lifecycle_model !== 'post-fs-data;metamodule-metamount-if-present;post-mount;service;boot-completed') throw Error('KSU lifecycle model');
if (d.lifecycle_model_status !== 'documented-sequence-only-not-execution-proof') throw Error('model overclaim guard');
if (d.boot_id !== '00000000-1111-2222-3333-444444444444' || d.uptime_seconds !== '123.456') throw Error('boot identity/uptime');
if (d.mount_namespace !== 'mnt:[98765]' || d.mountinfo_status !== 'filtered-target-relevant') throw Error('mount evidence');
if (!d.limitations.some(x => x.includes('not a per-stage execution trace'))) throw Error('limitations');
NODE
echo "v4 boot evidence snapshot tests: PASS"
