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
echo "${MOCK_ROM:-HyperOS}"
EOF
cat > "$TMP/engine/classifier.sh" <<'EOF'
#!/system/bin/sh
printf 'Roboto-Regular.ttf\\tsystem\\t100\\tcore-main\\tsafe\\tsans-serif\\tlatin\\n'
EOF
cat > "$TMP/engine/lang.sh" <<'EOF'
#!/system/bin/sh
echo latin
EOF
printf 'base.ttf\\n' > "$TMP/config/current"
out=$(MODDIR="$TMP" MOCK_ROM=HyperOS sh "$ROOT/module/engine/planner.sh")
printf '%s' "$out" | grep -q '"strategy":"theme-copy"' || { echo "HyperOS plan missing theme-copy: $out"; exit 1; }
printf '%s' "$out" | grep -q '"Roboto-Regular.ttf"' || { echo "HyperOS target missing: $out"; exit 1; }
if MODDIR="$TMP" MOCK_ROM=AOSP sh "$ROOT/module/engine/planner.sh" >/dev/null 2>&1; then
  echo "non-Xiaomi ROM unexpectedly received a plan"; exit 1
fi
echo "Xiaomi planner safety: pass"

