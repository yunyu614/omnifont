#!/system/bin/sh
set -eu
ROOT=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
SRC="$ROOT/module/mount/core/apply.sh"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/omnifont-backend-select.XXXXXX")
trap 'rm -rf "$TMP"' EXIT INT TERM
mkdir -p "$TMP/mount/core" "$TMP/engine" "$TMP/core/v4" "$TMP/config" "$TMP/fonts" "$TMP/mount/backend"
mkdir -p "$TMP/core/xiaomi"
cp "$ROOT/module/core/xiaomi/legacy-boot-gate.sh" "$TMP/core/xiaomi/"
cat > "$TMP/core/xiaomi/profile.sh" <<'EOF'
ofx_detect() {
    OFX_ROM="${MOCK_PROFILE_ROM:-unsupported}"
    OFX_DEVICE="${MOCK_DEVICE:-}"
    OFX_MODEL="${MOCK_MODEL:-}"
    OFX_SDK="${MOCK_SDK:-0}"
}
EOF
cp "$SRC" "$TMP/mount/core/apply.sh"
cat > "$TMP/engine/planner.sh" <<'EOF'
#!/system/bin/sh
printf 'Roboto-Regular.ttf\tfont.ttf\tsystem\n'
EOF
cat > "$TMP/engine/detector.sh" <<'EOF'
#!/system/bin/sh
echo "${MOCK_ROM:-AOSP}"
EOF
cat > "$TMP/engine/adapter.sh" <<'EOF'
#!/system/bin/sh
case "$1" in
  manager) echo "${MOCK_MANAGER:-KernelSU}" ;;
  magic) echo 1 ;;
esac
EOF
cat > "$TMP/core/v4/manager-detect.sh" <<'EOF'
ofv4_detect_manager() { OFV4_MANAGER="${MOCK_V4_MANAGER:-kernelsu}"; }
EOF
cat > "$TMP/core/v4/manager-capabilities.sh" <<'EOF'
ofv4_detect_manager_capabilities() {
    OFV4_PROVIDER_VALIDATION="${MOCK_PROVIDER_VALIDATION:-metadata-confirmed}"
    OFV4_PROVIDER_DISABLED=false
    OFV4_PROVIDER_SKIP_MOUNT=false
    OFV4_PROVIDER_REMOVE_PENDING=false
}
EOF
check_backend() {
    expected="$1"; shift
    OUT=$(MODDIR="$TMP" "$@" sh "$TMP/mount/core/apply.sh" --dry-run)
    case "$OUT" in *"\"backend\":\"$expected\""*) ;; *)
        echo "backend mismatch expected=$expected output=$OUT"; exit 1 ;;
    esac
}
check_backend theme_copy env MOCK_ROM=HyperOS MOCK_MANAGER=KernelSU
check_backend xiaomi_runtime_overlay env MOCK_ROM=HyperOS MOCK_PROFILE_ROM=hyperos MOCK_DEVICE=songyuan MOCK_SDK=37 MOCK_MANAGER=KernelSU
check_backend xiaomi_runtime_overlay env MOCK_ROM=HyperOS MOCK_PROFILE_ROM=unknown-xiaomi MOCK_DEVICE=songyuan MOCK_SDK=0
check_backend xiaomi_runtime_overlay env MOCK_ROM=HyperOS MOCK_MODEL=m098fe MOCK_SDK=36
check_backend xiaomi_runtime_overlay env MOCK_ROM=HyperOS 'MOCK_MODEL=Redmi K100PM'
check_backend theme_copy env MOCK_ROM=HyperOS MOCK_PROFILE_ROM=hyperos MOCK_DEVICE=other MOCK_SDK=37 MOCK_MANAGER=KernelSU
check_backend unsupported env MOCK_ROM=AOSP MOCK_MANAGER=Magisk
check_backend unsupported env MOCK_ROM=AOSP MOCK_MANAGER=KernelSU MOCK_PROVIDER_VALIDATION=metadata-confirmed
check_backend unsupported env MOCK_ROM=AOSP MOCK_MANAGER=KernelSU MOCK_PROVIDER_VALIDATION=missing-module-prop
echo "backend selection safety: pass"
