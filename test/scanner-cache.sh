#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
MODDIR="$TMP/module"
mkdir -p "$MODDIR/config" "$TMP/part_a/fonts" "$TMP/part_b/fonts"
printf 'version=4.0.0-test\n' > "$MODDIR/module.prop"
printf 'font-a' > "$TMP/part_a/fonts/Roboto-Regular.ttf"
printf 'font-b' > "$TMP/part_b/fonts/Roboto-Regular.ttf"
export MODDIR
export OMNI_FONT_DIRS="$TMP/part_a/fonts $TMP/part_b/fonts"

FIRST=$(sh "$ROOT/module/engine/scanner.sh" tsv)
COUNT=$(printf '%s\n' "$FIRST" | awk 'NF { n++ } END { print n+0 }')
[ "$COUNT" -eq 2 ] || {
    echo "expected duplicate basename in two partitions to produce 2 rows, got $COUNT" >&2
    printf '%s\n' "$FIRST" >&2
    exit 1
}
printf '%s\n' "$FIRST" | grep -F "$TMP/part_a/fonts/Roboto-Regular.ttf" >/dev/null
printf '%s\n' "$FIRST" | grep -F "$TMP/part_b/fonts/Roboto-Regular.ttf" >/dev/null

rm -f "$TMP/part_a/fonts/Roboto-Regular.ttf" "$TMP/part_b/fonts/Roboto-Regular.ttf"
SECOND=$(sh "$ROOT/module/engine/scanner.sh" tsv)
[ "$FIRST" = "$SECOND" ] || {
    echo "TSV cache was not reused for the same scan key" >&2
    exit 1
}
echo "scanner partition/cache tests: PASS"
