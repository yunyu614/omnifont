#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
for lib in state stage publish verify stock-proof journal withdrawal coordinator boot; do . "$ROOT/module/core/xiaomi/transaction-$lib.sh"; done
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
store="$TMP/store"; module="$TMP/module"
mkdir -m 700 "$store"
mkdir -p "$module/system/product/fonts"
printf candidate > "$TMP/font"
profile=$(printf profile | sha256sum | cut -d ' ' -f1)
stock=$(printf stock | sha256sum | cut -d ' ' -f1)
payload=$(ofxt_stage_hash "$TMP/font")
path=/product/fonts/MiSansVF.ttf
font="$module/system/product/fonts/MiSansVF.ttf"
initial=12345678-1234-1234-1234-123456789abc
withdrawal=22345678-1234-1234-1234-123456789abc:100:42:99
live=32345678-1234-1234-1234-123456789abc:100:42:99
printf 'gen\t%s\t%s\t%s\t%s\t%s\t0\n' "$profile" "$initial" "$path" "$stock" "$payload" > "$TMP/plan"
ofxt_stage_generation "$store" "$TMP/plan" "$TMP/font" >/dev/null
anchor=$(ofxt_stage_hash "$store/gen/manifest.tsv")
rev=$(ofxt_journal_advance "$store" absent initialize-stock "$profile")
rev=$(ofxt_journal_advance "$store" "$rev" stage "$anchor")
published=42345678-1234-1234-1234-123456789abc:100:42:99
result=$(ofxt_coordinate_overlay "$store" "$module" gen "$rev" publish "$profile" "$published"); rev=${result#* }
overlay='17 10 0:3 / /product rw - overlay KSU ro,lowerdir=/fixture:/product'
printf '%s\n' "$overlay" > "$TMP/mountinfo"
accept() { ofxt_accept_boot_proof "$store" "$module" gen "$anchor" "$rev" "$profile" "$1" "$2" "$path" "$3" "$TMP/mountinfo" "$4" "$5"; }
if accept "$initial:100:42:99" "$initial:100:42:99" "$payload" 17 "$overlay"; then
  echo 'same-boot activation unexpectedly accepted'; exit 1
fi
if accept "$published" "$published" "$payload" 17 "$overlay"; then
  echo 'same boot as publication unexpectedly accepted despite earlier staging'; exit 1
fi
rev=$(accept "$withdrawal" "$withdrawal" "$payload" 17 "$overlay")
[ "$(ofxt_journal_read "$store/journal.tsv" | cut -f 2)" = mounted ]
if accept "$withdrawal" "$withdrawal" "$payload" 17 "$overlay"; then
  echo 'duplicate activation unexpectedly accepted'; exit 1
fi
result=$(ofxt_coordinate_overlay "$store" "$module" gen "$rev" withdraw "$profile" "$withdrawal"); rev=${result#* }
record='19 10 0:1 / /product rw - erofs stock ro'
alternate='20 10 0:2 / /product rw - overlay KSU ro'
printf '%s\n' "$record" "$alternate" > "$TMP/mountinfo"
check() { ofxt_verify_stock_after_withdrawal "$store" "$module" gen "$anchor" "$profile" "$1" "$2" "$rev" "$path" "$3" "$TMP/mountinfo" "$4" "$record"; }
reject() { if check "$@"; then echo 'unexpected stock proof'; exit 1; fi; }
reject "$withdrawal" "$withdrawal" "$stock" 19
reject "$live" "${live%:*}:100" "$stock" 19
reject "$live" "$live" "$payload" 19
reject "$live" "$live" "$stock" 20
ln -s "$TMP/font" "$font"
reject "$live" "$live" "$stock" 19
[ -L "$font" ]; rm "$font"
receipt=$(cut -f4 "$store/journal.tsv")
[ "$(ofxt_withdrawal_read "$store" "$receipt" "$anchor")" = "$withdrawal" ]
check "$live" "$live" "$stock" 19
chmod 0600 "$store/withdrawal-$receipt.tsv"
cp "$store/withdrawal-$receipt.tsv" "$TMP/saved"
printf 'tampered\n' >> "$store/withdrawal-$receipt.tsv"
reject "$live" "$live" "$stock" 19
cp "$TMP/saved" "$store/withdrawal-$receipt.tsv"
[ "$(ofxt_journal_read "$store/journal.tsv" | cut -f 2)" = rollback-pending ]
if accept "$live" "$live" "$stock" 20 "$record"; then echo 'wrong stock layer unexpectedly accepted'; exit 1; fi
rev=$(accept "$live" "$live" "$stock" 19 "$record")
[ "$(ofxt_journal_read "$store/journal.tsv" | cut -f 2)" = stock ]
printf '%s\n' 'Xiaomi post-withdrawal stock verification: PASS'
