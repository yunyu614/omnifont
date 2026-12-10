#!/system/bin/sh
# Backend contract only. No generic backend may mutate targets unless a ROM
# profile explicitly declares support and all validation gates pass.

OFV4_BACKEND_API=1

ofv4_backend_result() {
    # Stable machine-readable result; callers must not parse message text.
    _ok=$1 _code=$2 _message=$3 _txid=${4:-none}
    printf '{"api":%s,"ok":%s,"code":"%s","message":"%s","transaction_id":"%s"}\n' \
        "$OFV4_BACKEND_API" "$_ok" "$_code" "$_message" "$_txid"
}

ofv4_backend_require_profile() {
    [ "${OFV4_PROFILE_VERIFIED:-0}" = 1 ] || {
        ofv4_backend_result false PROFILE_NOT_VERIFIED "Profile has no device evidence"
        return 1
    }
    [ "${OFV4_BACKEND_ENABLED:-0}" = 1 ] || {
        ofv4_backend_result false BACKEND_DISABLED "Backend is not enabled for this device"
        return 1
    }
    return 0
}

# Required backend entry points:
# detect / inspect / plan / validate / prepare / apply / verify / rollback / cleanup
# v4 starts with inspect-only adapters; apply is deliberately unavailable.
ofv4_backend_apply() {
    ofv4_backend_result false APPLY_NOT_IMPLEMENTED "No verified backend implementation"
    return 2
}
