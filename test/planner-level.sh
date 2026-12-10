#!/system/bin/sh
set -eu
ROOT=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/omnifont-planner.XXXXXX")
trap 'rm -rf "$TMP"' 0 HUP INT TERM
mkdir -p "$TMP/config" "$TMP/fonts" "$TMP/engine"
printf 'latin-font' > "$TMP/fonts/latin.ttf"
printf 'cjk-font' > "$TMP/fonts/cjk.ttf"
printf 'base-font' > "$TMP/fonts/base.ttf"
cat > "$TMP/engine/detector.sh" <<'EOF'
#!/system/bin/sh
echo AOSP
EOF
cat > "$TMP/engine/classifier.sh" <<'EOF'
#!/system/bin/sh
printf 'Roboto-Regular.ttf\tsystem\t100\tcore-main\tsafe\tsans-serif\tlatin\n'
printf 'NotoSansCJK-Regular.ttc\tproduct\t200\tcore-cjk\tsafe\tsans-serif\tzh\n'
printf 'DroidSans.ttf\tsystem\t100\tcore-latin\tsafe\tsans-serif\tlatin\n'
printf 'NotoSerif-Regular.ttf\tsystem\t150\tserif\tsafe\tserif\t\n'
EOF
cat > "$TMP/engine/lang.sh" <<'EOF'
#!/system/bin/sh
case "$1" in
    *latin*) echo latin ;;
    *cjk*) echo cjk ;;
    *) echo both ;;
esac
EOF
printf 'base.ttf\n' > "$TMP/config/current"
printf 'cjk.ttf\n' > "$TMP/config/cjk"
printf 'latin.ttf\n' > "$TMP/config/latin"
check_count() {
    level="$1"; expected="$2"
    printf '%s\n' "$level" > "$TMP/config/level"
    out=$(MODDIR="$TMP" sh "$ROOT/module/engine/planner.sh" tsv)
    got=$(printf '%s\n' "$out" | awk 'NF{n++} END{print n+0}')
    [ "$got" = "$expected" ] || { echo "level=$level expected=$expected got=$got output=$out"; exit 1; }
}
check_count safe 1
check_count core 3
check_count all 4
echo "planner level filtering: pass"
