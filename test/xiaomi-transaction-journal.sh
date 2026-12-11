#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
for lib in state stage journal; do . "$ROOT/module/core/xiaomi/transaction-$lib.sh"; done
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
store="$TMP/store"; mkdir -m 700 "$store" "$TMP/bin"
file="$store/journal.tsv"
anchor=$(printf proof | sha256sum | cut -d ' ' -f1)
advance() { ofxt_journal_advance "$store" "$1" "$2" "$anchor"; }
reject() { if advance "$@" >/dev/null 2>&1; then echo "unexpected transition: $*"; exit 1; fi; }
phase() { [ "$(ofxt_journal_read "$file" | cut -f 2)" = "$1" ]; }
reject absent stage
one=$(advance absent initialize-stock); phase stock
reject absent initialize-stock
two=$(advance "$one" stage); phase staged
reject "$one" verified-new-boot
reject "$two" verified-native-rendering
publish_intent=$(advance "$two" publish-intent); phase publishing
published=$(advance "$publish_intent" published); phase awaiting-boot
three=$(advance "$published" verified-new-boot); phase mounted
four=$(advance "$three" verified-native-rendering); phase committed
withdraw_intent=$(advance "$four" rollback-request); phase withdrawing
five=$(advance "$withdraw_intent" withdrawn); phase rollback-pending
six=$(advance "$five" verified-stock-boot); phase stock
[ "$one" != "$six" ]; reject "$one" stage
cat > "$TMP/bin/sync" <<'EOF'
#!/bin/sh
case "$FAIL:$1" in before:*/.journal.*|after:*/store) exit 5 ;; esac
exit 0
EOF
chmod +x "$TMP/bin/sync"
PATH="$TMP/bin:$PATH" FAIL=before reject "$six" stage
[ "$(ofxt_stage_hash "$file")" = "$six" ]; phase stock
PATH="$TMP/bin:$PATH" FAIL=after reject "$six" stage
phase staged
reject "$six" stage
latest=$(ofxt_stage_hash "$file")
mkdir "$store/.journal-lock"
reject "$latest" verified-new-boot
rmdir "$store/.journal-lock"
printf 'bad\n' >> "$file"
reject "$(ofxt_stage_hash "$file")" verified-new-boot
printf '%s\n' 'Xiaomi journal transitions, stale callbacks and sync failures: PASS'
