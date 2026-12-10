#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
MODDIR="$TMP/module"
mkdir -p "$MODDIR/config"
export MODDIR
OMNI_LOCK_DIR="$TMP/lock"
export OMNI_LOCK_DIR
. "$ROOT/module/core/operation-lock.sh"

omni_lock_acquire
[ -f "$OMNI_LOCK_DIR/pid" ]
if omni_lock_acquire; then
    echo "second acquisition unexpectedly succeeded" >&2
    exit 1
fi
omni_lock_release
[ ! -e "$OMNI_LOCK_DIR" ]

mkdir -p "$OMNI_LOCK_DIR"
printf '99999999\n' > "$OMNI_LOCK_DIR/pid"
printf 'previous-boot\n' > "$OMNI_LOCK_DIR/boot-id"
omni_lock_acquire
[ "$(cat "$OMNI_LOCK_DIR/pid")" = "$$" ]
omni_lock_release
[ ! -e "$OMNI_LOCK_DIR" ]

echo "operation lock tests: PASS"
