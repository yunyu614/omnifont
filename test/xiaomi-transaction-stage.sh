#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
. "$ROOT/module/core/xiaomi/transaction-stage.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
store="$TMP/store"
mkdir -m 700 "$store" "$TMP/bin"
printf 'fixture candidate\n' > "$TMP/font.ttf"
profile=$(printf profile | sha256sum | cut -d ' ' -f1)
stock=$(printf stock | sha256sum | cut -d ' ' -f1)
candidate=$(ofxt_stage_hash "$TMP/font.ttf")
boot=12345678-1234-1234-1234-123456789abc
manifest() {
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$profile" "$boot" "$2" "$stock" "$3" "$4" > "$TMP/approved.tsv"
}
stage() { ofxt_stage_generation "$store" "$TMP/approved.tsv" "$TMP/font.ttf"; }
reject() { if stage >/dev/null 2>&1; then echo 'unexpected staged generation'; exit 1; fi; }
target=/product/fonts/MiSansVF.ttf
manifest stable "$target" "$candidate" 0
[ "$(stage)" = stable ]
cmp "$store/stable/payload" "$TMP/font.ttf"
cmp "$store/stable/manifest.tsv" "$TMP/approved.tsv"
reject
manifest wrong-digest "$target" "$stock" 0
reject
[ ! -e "$store/wrong-digest" ]
manifest wrong-bytes "$target" "$profile" 0
reject
[ ! -e "$store/wrong-bytes" ]
manifest shared /system/fonts/NotoCJK.ttc "$candidate" 2
reject
manifest escape /product/fonts/../MiSansVF.ttf "$candidate" 0
reject
manifest unsafe "$target" "$candidate" 0
printf 'second row\n' >> "$TMP/approved.tsv"
reject
manifest busy "$target" "$candidate" 0
mkdir "$store/.stage-lock"
reject
rmdir "$store/.stage-lock"
cat > "$TMP/bin/sync" <<'EOF'
#!/bin/sh
case "$FAULT:$#" in before:3|after:1) exit 5 ;; esac
exit 0
EOF
chmod +x "$TMP/bin/sync"
manifest before "$target" "$candidate" 0
PATH="$TMP/bin:$PATH" FAULT=before reject
[ ! -e "$store/before" ]
manifest after "$target" "$candidate" 0
PATH="$TMP/bin:$PATH" FAULT=after reject
cmp "$store/after/payload" "$TMP/font.ttf"
cmp "$store/after/manifest.tsv" "$TMP/approved.tsv"
reject
[ -z "$(find "$store" -name '.stage*' -print)" ]
printf '%s\n' 'Xiaomi private staging and sync fault tests: PASS'
