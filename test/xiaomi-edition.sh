#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
PROFILE="$ROOT/module/core/xiaomi/profile.sh"
[ -f "$PROFILE" ]
sh -n "$PROFILE"
sh -n "$ROOT/module/core/xiaomi/plan.sh"
grep -q 'writable.*false' "$PROFILE"
grep -q 'TTC face index' "$ROOT/docs/XIAOMI-EDITION.md"
echo "Xiaomi Edition static checks passed"
