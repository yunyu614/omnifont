#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin" "$TMP/mod/core/xiaomi" "$TMP/mod/core/v4" "$TMP/mod/engine" "$TMP/mod/config"
cp "$ROOT/module/post-fs-data.sh" "$ROOT/module/post-mount.sh" "$ROOT/module/service.sh" "$TMP/mod/"
cp "$ROOT/module/core/xiaomi/legacy-boot-gate.sh" "$TMP/mod/core/xiaomi/"
export CALLED="$TMP/called"
cat > "$TMP/mod/core/v4/boot-probe.sh" <<'EOF'
ofv4_probe_record() { printf 'probe:%s\n' "$*" >> "$CALLED"; }
ofv4_probe_font_snapshot() { :; }
EOF
for s in boot-guard mount-engine; do
  printf '%s\n' 'printf "legacy:%s\n" "$*" >> "$CALLED"' > "$TMP/mod/engine/$s.sh"
done
cat > "$TMP/bin/getprop" <<'EOF'
#!/bin/sh
case "$1" in ro.product.device) echo "$DEVICE" ;; ro.product.model) echo "$MODEL" ;; *) exit 2 ;; esac
EOF
chmod +x "$TMP/bin/getprop"
export PATH="$TMP/bin:$PATH"
: > "$TMP/mod/config/boot-state"
for alias in device model commercial unknown; do
  export DEVICE=other MODEL=other
  case "$alias" in
    device) DEVICE=songyuan ;; model) MODEL=m098fe ;; commercial) MODEL='Redmi K100 Pro Max' ;; unknown) DEVICE=; MODEL= ;;
  esac
  : > "$CALLED"
  for hook in post-fs-data post-mount service; do sh "$TMP/mod/$hook.sh"; done
  [ "$(awk '/^probe:legacy-font-engine-locked$/{n++} END{print n+0}' "$CALLED")" = 3 ]
  if grep -q '^legacy:' "$CALLED"; then echo "legacy path reached: $alias"; exit 1; fi
done
export DEVICE=other MODEL=other
: > "$CALLED"
sh "$TMP/mod/post-fs-data.sh"
grep -q '^legacy:check$' "$CALLED"
grep -q '^legacy:start$' "$CALLED"
# Manual recovery commands must not bypass the startup lock.
mkdir -p "$TMP/mod/bin" "$TMP/mod/system/fonts" "$TMP/mod/mount/backend"
cp "$ROOT/module/bin/restore.sh" "$TMP/mod/bin/restore.sh"
cp "$ROOT/module/engine/boot-guard.sh" "$TMP/mod/engine/boot-guard.sh"
for backend in magic_mount standalone_bind theme_copy; do
  printf '%s\n' 'printf "legacy:backend:%s\n" "$*" >> "$CALLED"' > "$TMP/mod/mount/backend/$backend.sh"
done
printf 'keep\n' > "$TMP/mod/system/fonts/not-owned.ttf"
export DEVICE=songyuan MODEL=other
: > "$CALLED"
if out=$(sh "$TMP/mod/bin/restore.sh"); then echo 'generic restore unexpectedly admitted'; exit 1; fi
case "$out" in *LEGACY_RESTORE_LOCKED*) ;; *) exit 1 ;; esac
if out=$(MODDIR="$TMP/mod" sh "$TMP/mod/engine/boot-guard.sh" force-rollback); then echo 'manual force rollback unexpectedly admitted'; exit 1; fi
case "$out" in *LEGACY_RESTORE_LOCKED*) ;; *) exit 1 ;; esac
[ "$(cat "$TMP/mod/system/fonts/not-owned.ttf")" = keep ]
[ ! -s "$CALLED" ]
printf '%s\n' 'Xiaomi legacy startup and manual restore isolation: PASS'
