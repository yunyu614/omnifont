#!/system/bin/sh
# Optional, opt-in lifecycle probe. No font changes and no third-party script execution.
OFV4_PROBE_STATE_DIR=${OFV4_PROBE_STATE_DIR:-/data/adb/omnifont/boot-probe}
OFV4_PROBE_ENABLED_FILE="$OFV4_PROBE_STATE_DIR/boot-probe.enabled"
OFV4_PROBE_LOG="$OFV4_PROBE_STATE_DIR/boot-probe.jsonl"
OFV4_PROBE_MAX_BYTES=262144

_ofv4_probe_escape() {
    printf '%s' "$1" | awk '{
        gsub(/\\/, "\\\\");
        gsub(/"/, "\\\"");
        gsub(/\r/, "\\r");
        gsub(/\t/, "\\t");
        gsub(/\n/, "\\n");
        printf "%s", $0
    }'
}
_ofv4_probe_q() { printf '"%s"' "$(_ofv4_probe_escape "$1")"; }
_ofv4_probe_prop() {
    if command -v getprop >/dev/null 2>&1; then getprop "$1" 2>/dev/null; else printf ''; fi
}
ofv4_probe_enable() {
    mkdir -p "$OFV4_PROBE_STATE_DIR" 2>/dev/null || return 1
    chmod 0700 "$OFV4_PROBE_STATE_DIR" 2>/dev/null || true
    : > "$OFV4_PROBE_ENABLED_FILE" || return 1
    chmod 0600 "$OFV4_PROBE_ENABLED_FILE" 2>/dev/null || true
    echo "Boot probe enabled. New OmniFont lifecycle events will be appended to $OFV4_PROBE_LOG"
}
ofv4_probe_disable() {
    rm -f "$OFV4_PROBE_ENABLED_FILE" 2>/dev/null || return 1
    echo "Boot probe disabled. Existing records were preserved."
}
ofv4_probe_clear() {
    rm -f "$OFV4_PROBE_LOG" "$OFV4_PROBE_LOG.1" 2>/dev/null || return 1
    echo "Boot probe records cleared."
}
ofv4_probe_status() {
    if [ -f "$OFV4_PROBE_ENABLED_FILE" ]; then echo "enabled=true"; else echo "enabled=false"; fi
    echo "log=$OFV4_PROBE_LOG"
    if [ -f "$OFV4_PROBE_LOG" ]; then wc -l < "$OFV4_PROBE_LOG" | awk '{print "records="$1}'; else echo "records=0"; fi
}
ofv4_probe_record() {
    stage=${1:-unknown}
    # The default path is deliberately absent unless the user explicitly enables it.
    [ -f "$OFV4_PROBE_ENABLED_FILE" ] || return 0
    mkdir -p "$OFV4_PROBE_STATE_DIR" 2>/dev/null || return 0
    [ -r /proc/uptime ] && uptime=$(awk 'NR==1 {print $1; exit}' /proc/uptime 2>/dev/null) || uptime=unknown
    [ -r /proc/sys/kernel/random/boot_id ] && IFS= read -r boot_id < /proc/sys/kernel/random/boot_id || boot_id=unknown
    namespace=$(readlink /proc/self/ns/mnt 2>/dev/null); [ -n "$namespace" ] || namespace=unknown
    epoch=$(date +%s 2>/dev/null); case "$epoch" in ''|*[!0-9]*) epoch=0 ;; esac
    boot_completed=$(_ofv4_probe_prop sys.boot_completed)
    bootanim=$(_ofv4_probe_prop init.svc.bootanim)
    manager=unknown
    [ -n "${APATCH:-}" ] && manager=apatch
    [ -n "${KSU:-}" ] && [ "$manager" = unknown ] && manager=kernelsu
    [ -n "${MAGISK_VER:-}" ] && manager=magisk
    guard_phase=unknown
    if [ -n "${OFV4_PROBE_GUARD_STATE_PATH:-}" ] && [ -r "$OFV4_PROBE_GUARD_STATE_PATH" ]; then
        guard_phase=$(sed -n 's/^phase=//p' "$OFV4_PROBE_GUARD_STATE_PATH" 2>/dev/null | head -1)
        [ -n "$guard_phase" ] || guard_phase=state-present-phase-unknown
    fi
    detail=${2:-}
    # Keep only a tiny, path-filtered mount summary; never dump the full mount table.
    mount_summary=unavailable
    if [ -r /proc/self/mountinfo ]; then
        mount_summary=$(awk '$5=="/system/fonts" || $5=="/product/fonts" || $5=="/system_ext/fonts" || $5=="/vendor/fonts" { if (n++) printf ";"; printf "%s", $5 }' /proc/self/mountinfo 2>/dev/null)
        [ -n "$mount_summary" ] || mount_summary=no-target-mountpoint-line
    fi
    bytes=0
    [ -f "$OFV4_PROBE_LOG" ] && bytes=$(wc -c < "$OFV4_PROBE_LOG" 2>/dev/null)
    case "$bytes" in ''|*[!0-9]*) bytes=0 ;; esac
    if [ "$bytes" -ge "$OFV4_PROBE_MAX_BYTES" ]; then
        rm -f "$OFV4_PROBE_LOG.1" 2>/dev/null
        mv "$OFV4_PROBE_LOG" "$OFV4_PROBE_LOG.1" 2>/dev/null || : > "$OFV4_PROBE_LOG"
    fi
    line="{\"schema\":\"omnifont.boot-probe.v1\",\"event\":$(_ofv4_probe_q "$stage"),\"detail\":$(_ofv4_probe_q "$detail"),\"boot_guard_phase\":$(_ofv4_probe_q "$guard_phase"),\"epoch\":$epoch,\"uptime_seconds\":$(_ofv4_probe_q "$uptime"),\"boot_id\":$(_ofv4_probe_q "$boot_id"),\"mount_namespace\":$(_ofv4_probe_q "$namespace"),\"manager_hint\":$(_ofv4_probe_q "$manager"),\"sys_boot_completed\":$(_ofv4_probe_q "$boot_completed"),\"bootanim\":$(_ofv4_probe_q "$bootanim"),\"font_mountpoints\":$(_ofv4_probe_q "$mount_summary")}"
    printf '%s\n' "$line" >> "$OFV4_PROBE_LOG" 2>/dev/null || return 0
    chmod 0600 "$OFV4_PROBE_LOG" 2>/dev/null || true
    return 0
}
case "${1:-}" in
    enable) ofv4_probe_enable ;;
    disable) ofv4_probe_disable ;;
    status) ofv4_probe_status ;;
    clear) ofv4_probe_clear ;;
    record) ofv4_probe_record "${2:-unknown}" ;;
esac
