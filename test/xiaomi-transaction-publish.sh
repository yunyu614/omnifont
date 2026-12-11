#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
. "$ROOT/module/core/xiaomi/transaction-stage.sh"
. "$ROOT/module/core/xiaomi/transaction-publish.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
store="$TMP/store"; module="$TMP/module"
mkdir -m 700 "$store" "$TMP/bin"
mkdir -p "$module/system/product/fonts" "$module/system/fonts"
printf candidate > "$TMP/font"
printf unrelated > "$module/system/fonts/MiSansVF.ttf"
profile=$(printf profile | sha256sum | cut -d ' ' -f1)
stock=$(printf stock | sha256sum | cut -d ' ' -f1)
payload=$(ofxt_stage_hash "$TMP/font")
path=/product/fonts/MiSansVF.ttf
published="$module/system/product/fonts/MiSansVF.ttf"
printf 'gen\t%s\t12345678-1234-1234-1234-123456789abc\t%s\t%s\t%s\t0\n' "$profile" "$path" "$stock" "$payload" > "$TMP/plan"
ofxt_stage_generation "$store" "$TMP/plan" "$TMP/font" >/dev/null
anchor=$(ofxt_stage_hash "$store/gen/manifest.tsv")
publish() { ofxt_publish_one "$store" "$module" "$path" "$@"; }
reject() { if publish "$@" >/dev/null 2>&1; then echo 'unexpected successful publication'; exit 1; fi; }
reject absent gen "$stock"
[ ! -e "$published" ]
[ "$(publish absent gen "$anchor")" = overlay-pending-reboot ]
cmp "$published" "$TMP/font"
reject absent gen "$anchor"
reject "$payload" gen "$anchor"
reject "$stock" stock absent
[ "$(publish "$payload" stock absent)" = stock-pending-reboot ]
[ ! -e "$published" ]
[ "$(cat "$module/system/fonts/MiSansVF.ttf")" = unrelated ]
ln -s "$TMP/font" "$published"
reject "$payload" stock absent
[ -L "$published" ]; rm "$published"
cat > "$TMP/bin/sync" <<'EOF'
#!/bin/sh
case "$FAIL:$1" in first:*/.publish.*|last:*/fonts) exit 5 ;; esac
exit 0
EOF
chmod +x "$TMP/bin/sync"
PATH="$TMP/bin:$PATH" FAIL=first reject absent gen "$anchor"
[ ! -e "$published" ]
PATH="$TMP/bin:$PATH" FAIL=last reject absent gen "$anchor"
cmp "$published" "$TMP/font"
reject absent gen "$anchor"
[ "$(publish "$payload" stock absent)" = stock-pending-reboot ]
[ -f "$store/gen/payload" ]
printf '%s\n' 'Xiaomi exact overlay publication and withdrawal: PASS'
