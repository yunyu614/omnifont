#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
. "$ROOT/module/core/xiaomi/transaction-state.sh"
allowed() {
  ofxt_transition "$1" "$2"
  [ "$OFXT_NEXT" = "$3" ] && [ -z "$OFXT_ERROR" ] || exit 1
}
denied() {
  if ofxt_transition "$1" "$2"; then echo "unexpected transition: $1/$2"; exit 1; fi
  [ "$OFXT_NEXT" = "$1" ] && [ "$OFXT_ERROR" = INVALID_PHASE_EVENT ] || exit 1
}
allowed stock stage staged
denied staged verified-native-rendering
denied staged verified-stock-boot
denied staged verified-new-boot
allowed staged publish-intent publishing
denied publishing verified-new-boot
allowed publishing published awaiting-boot
allowed awaiting-boot verified-new-boot mounted
allowed mounted verified-native-rendering committed
denied mounted stage
denied committed stage
allowed staged discard-unpublished stock
allowed awaiting-boot activation-failed withdrawing
allowed withdrawing withdrawn rollback-pending
denied rollback-pending verified-new-boot
denied rollback-pending verified-prior-boot
allowed committed rollback-request withdrawing
allowed rollback-pending verified-stock-boot stock
allowed mounted recovery-error recovery-required
denied recovery-required stage
denied recovery-required verified-stock-boot
ofxt_same_context generation-a boot-b generation-a boot-b
if ofxt_same_context generation-a boot-b generation-a boot-a ||
   ofxt_same_context generation-a boot-b generation-b boot-b ||
   ofxt_same_context generation-a '' generation-a ''; then
  echo 'stale or empty context accepted'; exit 1
fi
printf '%s\n' 'Xiaomi transaction phase transitions: PASS'
