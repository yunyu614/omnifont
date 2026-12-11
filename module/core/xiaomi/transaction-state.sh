#!/system/bin/sh
# Pure phase reducer; no files, mounts, or environment flags authorize writes.
# Future coordinator must generate events after checking durable state and live evidence.
# Source this file; both functions leave their results in OFXT_NEXT / OFXT_ERROR.
ofxt_transition() {
  OFXT_NEXT=$1; OFXT_ERROR=
  case "$1:$2" in
    stock:stage) OFXT_NEXT=staged ;;
    staged:publish-intent) OFXT_NEXT=publishing ;;
    publishing:published) OFXT_NEXT=awaiting-boot ;;
    awaiting-boot:verified-new-boot) OFXT_NEXT=mounted ;;
    mounted:verified-native-rendering) OFXT_NEXT=committed ;;
    staged:discard-unpublished) OFXT_NEXT=stock ;;
    awaiting-boot:rollback-request|mounted:rollback-request|committed:rollback-request|awaiting-boot:activation-failed|mounted:activation-failed) OFXT_NEXT=withdrawing ;;
    withdrawing:withdrawn) OFXT_NEXT=rollback-pending ;;
    rollback-pending:verified-stock-boot) OFXT_NEXT=stock ;;
    staged:recovery-error|publishing:recovery-error|awaiting-boot:recovery-error|mounted:recovery-error|committed:recovery-error|withdrawing:recovery-error|rollback-pending:recovery-error|stock:recovery-error) OFXT_NEXT=recovery-required ;;
    *) OFXT_ERROR=INVALID_PHASE_EVENT; return 1 ;;
  esac
}

# Compare a fixed generation/boot pair from a phase-bound journal against a
# callback. Empty or caller-supplied values are not proof; this guards against
# accidentally accepting a prior boot's callback once inputs are trusted.
ofxt_same_context() {
  [ -n "$1" ] && [ -n "$2" ] && [ "$1" = "$3" ] && [ "$2" = "$4" ]
}
