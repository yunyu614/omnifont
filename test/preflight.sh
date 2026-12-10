#!/system/bin/sh
set -eu
ROOT=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
SRC="$ROOT/module/core/preflight.sh"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/omnifont-preflight.XXXXXX")
trap 'rm -rf "$TMP"' EXIT INT TERM
mkdir -p "$TMP/config" "$TMP/fonts" "$TMP/font" "$TMP/engine" "$TMP/mount/backend"
cp "$SRC" "$TMP/core-preflight.sh"
cat > "$TMP/font/engine.sh" <<'EOF'
#!/system/bin/sh
echo '{"ok":true}'
EOF
cat > "$TMP/engine/adapter.sh" <<'EOF'
#!/system/bin/sh
echo KernelSU
EOF
cat > "$TMP/engine/detector.sh" <<'EOF'
#!/system/bin/sh
echo AOSP
EOF
cat > "$TMP/engine/planner.sh" <<'EOF'
#!/system/bin/sh
printf 'Roboto-Regular.ttf\tvalid.ttf\tsystem\n'
EOF
printf 'font-data' > "$TMP/fonts/valid.ttf"
printf 'valid.ttf\n' > "$TMP/config/current"
OUT=$(MODDIR="$TMP" OMNI_PREFLIGHT_SKIP_MANAGER=1 sh "$TMP/core-preflight.sh")
case "$OUT" in *'"ok":true'*) ;; *) echo "valid preflight rejected: $OUT"; exit 1 ;; esac
printf '霞鶩 文楷.ttf\n' > "$TMP/config/current"
printf 'font-data' > "$TMP/fonts/霞鶩 文楷.ttf"
OUT=$(MODDIR="$TMP" OMNI_PREFLIGHT_SKIP_MANAGER=1 sh "$TMP/core-preflight.sh")
case "$OUT" in *'"ok":true'*) ;; *) echo "UTF-8/space font name rejected: $OUT"; exit 1 ;; esac
printf '../outside.ttf\n' > "$TMP/config/current"
if MODDIR="$TMP" OMNI_PREFLIGHT_SKIP_MANAGER=1 sh "$TMP/core-preflight.sh" >/dev/null 2>&1; then
    echo "path traversal was accepted"; exit 1
fi
printf 'missing.ttf\n' > "$TMP/config/current"
if MODDIR="$TMP" OMNI_PREFLIGHT_SKIP_MANAGER=1 sh "$TMP/core-preflight.sh" >/dev/null 2>&1; then
    echo "missing font was accepted"; exit 1
fi
printf 'valid.ttf\n' > "$TMP/config/current"
cat > "$TMP/engine/adapter.sh" <<'EOF'
#!/system/bin/sh
echo Unknown
EOF
if MODDIR="$TMP" sh "$TMP/core-preflight.sh" >/dev/null 2>&1; then
    echo "unknown manager was accepted"; exit 1
fi
# KernelSU without a validated metamodule must not reach the mount backend.
mkdir -p "$TMP/core/v4"
cat > "$TMP/engine/adapter.sh" <<'EOF'
#!/system/bin/sh
echo KernelSU
EOF
cat > "$TMP/core/v4/manager-detect.sh" <<'EOF'
ofv4_detect_manager() { OFV4_MANAGER=kernelsu; }
EOF
cat > "$TMP/core/v4/manager-capabilities.sh" <<'EOF'
ofv4_detect_manager_capabilities() {
    OFV4_PROVIDER_VALIDATION=missing-module-prop
    OFV4_PROVIDER_DISABLED=unknown
    OFV4_PROVIDER_SKIP_MOUNT=false
    OFV4_PROVIDER_REMOVE_PENDING=false
}
EOF
if MODDIR="$TMP" sh "$TMP/core-preflight.sh" >/dev/null 2>&1; then
    echo "KernelSU without metamodule was accepted"; exit 1
fi
cat > "$TMP/core/v4/manager-capabilities.sh" <<'EOF'
ofv4_detect_manager_capabilities() {
    OFV4_PROVIDER_VALIDATION=metadata-confirmed
    OFV4_PROVIDER_DISABLED=false
    OFV4_PROVIDER_SKIP_MOUNT=false
    OFV4_PROVIDER_REMOVE_PENDING=false
}
EOF
OUT=$(MODDIR="$TMP" sh "$TMP/core-preflight.sh")
case "$OUT" in *'"ok":true'*) ;; *) echo "valid KSU provider rejected: $OUT"; exit 1 ;; esac
# A probe-only standalone bind must never be accepted as a global font backend.
cat > "$TMP/core/v4/manager-capabilities.sh" <<'EOF'
ofv4_detect_manager_capabilities() {
    OFV4_PROVIDER_VALIDATION=missing-module-prop
    OFV4_PROVIDER_DISABLED=unknown
    OFV4_PROVIDER_SKIP_MOUNT=false
    OFV4_PROVIDER_REMOVE_PENDING=false
}
EOF
cat > "$TMP/mount/backend/standalone_bind.sh" <<'EOF'
#!/system/bin/sh
echo '{"ok":true,"available":true}'
EOF
: > "$TMP/config/standalone-enabled"
if MODDIR="$TMP" sh "$TMP/core-preflight.sh" >/dev/null 2>&1; then
    echo "probe-only standalone bind was accepted as a global backend"; exit 1
fi
rm -f "$TMP/config/standalone-enabled"

# HyperOS theme-copy does not use a system overlay provider.
cat > "$TMP/engine/detector.sh" <<'EOF'
#!/system/bin/sh
echo HyperOS
EOF
cat > "$TMP/core/v4/manager-capabilities.sh" <<'EOF'
ofv4_detect_manager_capabilities() {
    OFV4_PROVIDER_VALIDATION=missing-module-prop
    OFV4_PROVIDER_DISABLED=unknown
    OFV4_PROVIDER_SKIP_MOUNT=false
    OFV4_PROVIDER_REMOVE_PENDING=false
}
EOF
mkdir -p "$TMP/mount/backend"
: > "$TMP/mount/backend/theme_copy.sh"
: > "$TMP/font/rename.sh"
OUT=$(MODDIR="$TMP" sh "$TMP/core-preflight.sh")
case "$OUT" in *'"ok":true'*) ;; *) echo "HyperOS theme-copy incorrectly required metamodule: $OUT"; exit 1 ;; esac
echo "font apply preflight: pass"
