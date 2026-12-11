#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
for lib in state stage journal publish verify withdrawal coordinator; do . "$ROOT/module/core/xiaomi/transaction-$lib.sh"; done
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
profile=$(printf profile | sha256sum | cut -d ' ' -f1)
stock=$(printf stock | sha256sum | cut -d ' ' -f1)
printf candidate > "$TMP/font"
payload=$(ofxt_stage_hash "$TMP/font")
path=/product/fonts/MiSansVF.ttf
mkdir "$TMP/bin"
cat > "$TMP/bin/sync" <<'EOF'
#!/bin/sh
case "$1" in */fonts) exit 5 ;; esac
exit 0
EOF
chmod +x "$TMP/bin/sync"
setup() {
  store="$TMP/$1-store"; module="$TMP/$1-module"
  mkdir -m 700 "$store"
  mkdir -p "$module/system/product/fonts"
  font="$module/system/product/fonts/MiSansVF.ttf"
  printf 'gen\t%s\t12345678-1234-1234-1234-123456789abc\t%s\t%s\t%s\t0\n' "$profile" "$path" "$stock" "$payload" > "$TMP/plan"
  ofxt_stage_generation "$store" "$TMP/plan" "$TMP/font" >/dev/null
  anchor=$(ofxt_stage_hash "$store/gen/manifest.tsv")
  rev=$(ofxt_journal_advance "$store" absent initialize-stock "$profile")
  rev=$(ofxt_journal_advance "$store" "$rev" stage "$anchor")
}
context=22345678-1234-1234-1234-123456789abc:100:42:99
coordinate() { ofxt_coordinate_overlay "$store" "$module" gen "$1" "$2" "$3" "${4-$context}"; }
reject() { if coordinate "$@" >/dev/null 2>&1; then echo 'unexpected coordinator success'; exit 1; fi; }
phase() { [ "$(ofxt_journal_read "$store/journal.tsv" | cut -f 2)" = "$1" ]; }
setup normal
reject "$rev" publish "$stock"
reject "$rev" publish "$profile" ''
phase staged
[ ! -e "$font" ]
result=$(coordinate "$rev" publish "$profile"); stage_rev=$rev; rev=${result#* }
[ "${result%% *}" = overlay-pending-reboot ]; phase awaiting-boot; cmp "$font" "$TMP/font"
reject "$stage_rev" withdraw "$profile"
reject "$rev" withdraw "$profile" ''
result=$(coordinate "$rev" withdraw "$profile")
[ "${result%% *}" = stock-pending-reboot ]; phase rollback-pending; [ ! -e "$font" ]
[ -f "$store/gen/manifest.tsv" ]; cmp "$store/gen/payload" "$TMP/font"
setup interrupted
PATH="$TMP/bin:$PATH" reject "$rev" publish "$profile"
phase publishing; cmp "$font" "$TMP/font"
rev=$(ofxt_stage_hash "$store/journal.tsv")
reject "$rev" publish "$profile"; reject "$rev" withdraw "$profile"
reject "$rev" reconcile "$profile" "32345678-1234-1234-1234-123456789abc:100:42:99"
PATH="$TMP/bin:$PATH" reject "$rev" reconcile "$profile"
phase publishing
chmod 0600 "$font"; reject "$rev" reconcile "$profile"; chmod 0644 "$font"
result=$(coordinate "$rev" reconcile "$profile")
[ "${result%% *}" = overlay-pending-reboot ]; phase awaiting-boot; cmp "$font" "$TMP/font"
reject "$rev" reconcile "$profile"
setup foreign
printf foreign > "$font"
reject "$rev" publish "$profile"
phase publishing; [ "$(cat "$font")" = foreign ]
rev=$(ofxt_stage_hash "$store/journal.tsv")
reject "$rev" reconcile "$profile"
[ "$(cat "$font")" = foreign ]
setup interrupted-withdrawal
result=$(coordinate "$rev" publish "$profile"); rev=${result#* }
PATH="$TMP/bin:$PATH" reject "$rev" withdraw "$profile"
phase withdrawing; [ ! -e "$font" ]
rev=$(ofxt_stage_hash "$store/journal.tsv")
reject "$rev" withdraw "$profile"
reject "$rev" reconcile "$profile" "32345678-1234-1234-1234-123456789abc:100:42:99"
ln -s "$TMP/font" "$font"
reject "$rev" reconcile "$profile"
[ -L "$font" ]; rm "$font"
result=$(coordinate "$rev" reconcile "$profile")
[ "${result%% *}" = stock-pending-reboot ]; phase rollback-pending
[ ! -e "$font" ]
printf '%s\n' 'Xiaomi coordinator intent, publication and rollback fault tests: PASS'
