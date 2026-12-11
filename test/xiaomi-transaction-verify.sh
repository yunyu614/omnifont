#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
. "$ROOT/module/core/xiaomi/transaction-stage.sh"
. "$ROOT/module/core/xiaomi/transaction-verify.sh"
. "$ROOT/module/core/xiaomi/transaction-state.sh"
. "$ROOT/module/core/xiaomi/transaction-journal.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -m 700 "$TMP/store"
printf candidate > "$TMP/payload"
profile=$(printf profile | sha256sum | cut -d ' ' -f1)
stock=$(printf stock | sha256sum | cut -d ' ' -f1)
payload=$(ofxt_stage_hash "$TMP/payload")
boot=12345678-1234-1234-1234-123456789abc
live=22345678-1234-1234-1234-123456789abc:1234:50:123
path=/product/fonts/MiSansVF.ttf
printf 'gen\t%s\t%s\t%s\t%s\t%s\t0\n' "$profile" "$boot" "$path" "$stock" "$payload" > "$TMP/plan"
ofxt_stage_generation "$TMP/store" "$TMP/plan" "$TMP/payload" >/dev/null
record='19 10 0:1 / /product/fonts rw - overlay KSU ro,lowerdir=/mnt/expected:/product/fonts'
other='20 10 0:2 / /product/fonts rw - ext4 stock ro'
wrong_path='21 10 0:1 / /system/fonts rw - overlay KSU ro,lowerdir=/mnt/expected:/system/fonts'
printf '%s\n' "$record" "$other" "$wrong_path" > "$TMP/mountinfo"
check() { ofxt_verify_mounted "$TMP/store/gen" "$1" "$2" "$3" "$4" "$TMP/mountinfo" "$5" "$6"; }
reject() { if check "$@"; then echo "unexpected mounted proof"; exit 1; fi; }
rev=$(ofxt_journal_advance "$TMP/store" absent initialize-stock "$profile")
manifest_anchor=$(ofxt_stage_hash "$TMP/store/gen/manifest.tsv")
rev=$(ofxt_journal_advance "$TMP/store" "$rev" stage "$manifest_anchor")
# This fixture co-simulates provider publication. Its physical file operations
# are tested separately in xiaomi-transaction-coordinator.sh.
rev=$(ofxt_journal_advance "$TMP/store" "$rev" publish-intent "$manifest_anchor")
rev=$(ofxt_journal_advance "$TMP/store" "$rev" published "$manifest_anchor")
# Only submit the mounted event after successful proof.
check "$profile" "$live" "$path" "$payload" 19 "$record"
rev=$(ofxt_journal_advance "$TMP/store" "$rev" verified-new-boot "$manifest_anchor")
[ "$(ofxt_journal_read "$TMP/store/journal.tsv" | cut -f 2)" = mounted ]
reject "$profile" "$boot:1234:50:123" "$path" "$payload" 19 "$record"
reject "$profile" "${live%:*}" "$path" "$payload" 19 "$record"
reject "$stock" "$live" "$path" "$payload" 19 "$record"
reject "$profile" "$live" /system/fonts/MiSansVF.ttf "$payload" 19 "$record"
reject "$profile" "$live" "$path" "$stock" 19 "$record"
reject "$profile" "$live" "$path" "$payload" 20 "$record"
reject "$profile" "$live" "$path" "$payload" 21 "$wrong_path"
reject "$profile" "$live" "$path" "$payload" 19 ''
printf '%s\n' "$record" >> "$TMP/mountinfo"
reject "$profile" "$live" "$path" "$payload" 19 "$record"
set -- $(ofxt_observe_open_file "$TMP/payload")
[ "$#" -eq 2 ] && [ "$2" = "$payload" ]
ofxt_mount_record /proc/self/mountinfo "$1" >/dev/null
printf '%s\n' 'Xiaomi mounted proof and file-descriptor observation: PASS'
