#!/system/bin/sh
# Optional, opt-in lifecycle probe. No font changes and no third-party script execution.
OFV4_PROBE_STATE_DIR=${OFV4_PROBE_STATE_DIR:-/data/adb/omnifont/boot-probe}
OFV4_PROBE_ENABLED_FILE="$OFV4_PROBE_STATE_DIR/boot-probe.enabled"
OFV4_PROBE_LOG="$OFV4_PROBE_STATE_DIR/boot-probe.jsonl"
OFV4_PROBE_MAX_BYTES=262144
OFV4_PROBE_SYSTEM_FONTS_DIR=${OFV4_PROBE_SYSTEM_FONTS_DIR:-/system/fonts}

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
_ofv4_probe_file_cksum() {
    [ -f "$1" ] || { printf 'missing'; return 0; }
    cksum "$1" 2>/dev/null | awk '{print $1 ":" $2}'
}
_ofv4_probe_moddir() {
    [ -n "${OFV4_PROBE_MODULE_DIR:-}" ] && { printf '%s' "$OFV4_PROBE_MODULE_DIR"; return; }
    if [ -n "${MODDIR:-}" ] && [ -f "$MODDIR/module.prop" ]; then
        printf '%s' "$MODDIR"; return
    fi
    _candidate=$(cd -- "$(dirname -- "$0")/../.." 2>/dev/null && pwd)
    if [ -n "$_candidate" ] && [ -f "$_candidate/module.prop" ]; then printf '%s' "$_candidate"; return; fi
    printf '/data/adb/modules/omnifont'
}
ofv4_probe_overlay_evidence() {
    _moddir=$(_ofv4_probe_moddir)
    _state="$_moddir/config/xiaomi-runtime-overlay.state"
    [ -f "$_state" ] || { printf 'overlay_state=absent'; return 0; }
    _items=
    for _spec in latin:Roboto-Regular.ttf cjk:MiSansL3.otf ttc:NotoSansCJK-Regular.ttc; do
        _key=${_spec%%:*}
        _file=${_spec#*:}
        _expected=$(sed -n "s/^hash_$_key=//p" "$_state" 2>/dev/null | head -1)
        _actual=$(_ofv4_probe_file_cksum "$OFV4_PROBE_SYSTEM_FONTS_DIR/$_file")
        if [ -z "$_expected" ]; then _status=no-expected
        elif [ "$_actual" = missing ]; then _status=missing
        elif [ "$_actual" = "$_expected" ]; then _status=match
        else _status=mismatch
        fi
        _items="${_items}${_items:+,}$_file:$_status"
    done
    printf 'overlay_state=present;active_files=%s' "$_items"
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
ofv4_probe_report() {
    if [ -f "$OFV4_PROBE_LOG" ]; then
        cat "$OFV4_PROBE_LOG"
    else
        echo "No boot probe records."
    fi
}
ofv4_probe_status_json() {
    enabled=false
    [ -f "$OFV4_PROBE_ENABLED_FILE" ] && enabled=true
    records=0
    [ -f "$OFV4_PROBE_LOG" ] && records=$(wc -l < "$OFV4_PROBE_LOG" 2>/dev/null | tr -d ' ')
    case "$records" in ''|*[!0-9]*) records=0 ;; esac
    printf '{"schema":"omnifont.boot-probe-status.v1","enabled":%s,"records":%s}\n' "$enabled" "$records"
}
ofv4_probe_report_json() {
    enabled=false
    [ -f "$OFV4_PROBE_ENABLED_FILE" ] && enabled=true
    printf '{"schema":"omnifont.boot-probe-report.v1","enabled":%s,"events":[' "$enabled"
    if [ -f "$OFV4_PROBE_LOG" ]; then
        awk 'BEGIN { first = 1 } NF { if (!first) printf ","; printf "%s", $0; first = 0 }' "$OFV4_PROBE_LOG" 2>/dev/null
    fi
    printf ']}'
}
ofv4_probe_status() {
    if [ -f "$OFV4_PROBE_ENABLED_FILE" ]; then echo "enabled=true"; else echo "enabled=false"; fi
    echo "log=$OFV4_PROBE_LOG"
    if [ -f "$OFV4_PROBE_LOG" ]; then wc -l < "$OFV4_PROBE_LOG" | awk '{print "records="$1}'; else echo "records=0"; fi
}
# Opt-in, bounded FontManagerService snapshot. This is diagnostic only:
# it never changes font configuration or files. A timeout is mandatory so
# lifecycle hooks cannot wait indefinitely on cmd font dump.
ofv4_probe_font_snapshot() {
    _stage=${1:-unknown}
    [ -f "$OFV4_PROBE_ENABLED_FILE" ] || return 0
    _overlay_evidence=$(ofv4_probe_overlay_evidence)
    if ! command -v cmd >/dev/null 2>&1; then
        ofv4_probe_record "runtime-font-snapshot-$_stage" "runtime_status=cmd-unavailable;$_overlay_evidence"
        return 0
    fi
    if ! command -v timeout >/dev/null 2>&1; then
        ofv4_probe_record "runtime-font-snapshot-$_stage" "runtime_status=timeout-command-unavailable;$_overlay_evidence"
        return 0
    fi
    if _raw=$(timeout 2 cmd font dump 2>/dev/null); then
        _dump_rc=0
    else
        _dump_rc=$?
    fi
    if [ "$_dump_rc" -ne 0 ]; then
        ofv4_probe_record "runtime-font-snapshot-$_stage" "runtime_status=timeout-or-command-failed;exit_code=$_dump_rc;$_overlay_evidence"
        return 0
    fi
    _summary=$(printf '%s\n' "$_raw" | awk '
      BEGIN { keep = 0; bytes = 0; count = 0; limit = 4096 }
      /^[[:space:]]*Named Family / {
        keep = ($0 ~ /\(sans-serif\)/)
        if (keep) { line = $0; if (bytes + length(line) + 1 <= limit) { print line; bytes += length(line) + 1; count++ } else exit }
        next
      }
      /^[[:space:]]*Fallback Family / {
        keep = ($0 ~ /lang="(zh|zh-Hans|zh-Hant)"/)
        if (keep) { line = $0; if (bytes + length(line) + 1 <= limit) { print line; bytes += length(line) + 1; count++ } else exit }
        next
      }
      keep && /style =|Font is updated from/ {
        line = $0
        if (bytes + length(line) + 1 <= limit) { print line; bytes += length(line) + 1; count++ } else exit
      }
      END { }
    ' 2>/dev/null)
    if [ -z "$_summary" ]; then
        ofv4_probe_record "runtime-font-snapshot-$_stage" "runtime_status=unavailable-or-unrecognized;$_overlay_evidence"
        return 0
    fi
    _summary_bytes=$(printf '%s' "$_summary" | wc -c | tr -d ' ')
    _summary_hash=$(printf '%s' "$_summary" | cksum 2>/dev/null | awk '{print $1 ":" $2}')
    ofv4_probe_record "runtime-font-snapshot-$_stage" "runtime_status=observed;summary_bytes=$_summary_bytes;summary_cksum=$_summary_hash;$_overlay_evidence;summary=$_summary"
    return 0
}

ofv4_probe_record() {
    _ofv4_probe_stage=${1:-unknown}
    # The default path is deliberately absent unless the user explicitly enables it.
    [ -f "$OFV4_PROBE_ENABLED_FILE" ] || return 0
    mkdir -p "$OFV4_PROBE_STATE_DIR" 2>/dev/null || return 0
    [ -r /proc/uptime ] && _ofv4_probe_uptime=$(awk 'NR==1 {print $1; exit}' /proc/uptime 2>/dev/null) || _ofv4_probe_uptime=unknown
    [ -r /proc/sys/kernel/random/boot_id ] && IFS= read -r _ofv4_probe_boot_id < /proc/sys/kernel/random/boot_id || _ofv4_probe_boot_id=unknown
    _ofv4_probe_namespace=$(readlink /proc/self/ns/mnt 2>/dev/null); [ -n "$_ofv4_probe_namespace" ] || _ofv4_probe_namespace=unknown
    _ofv4_probe_epoch=$(date +%s 2>/dev/null); case "$_ofv4_probe_epoch" in ''|*[!0-9]*) _ofv4_probe_epoch=0 ;; esac
    _ofv4_probe_boot_completed=$(_ofv4_probe_prop sys.boot_completed)
    _ofv4_probe_bootanim=$(_ofv4_probe_prop init.svc.bootanim)
    _ofv4_probe_manager=unknown
    [ -n "${APATCH:-}" ] && _ofv4_probe_manager=apatch
    [ -n "${KSU:-}" ] && [ "$_ofv4_probe_manager" = unknown ] && _ofv4_probe_manager=kernelsu
    [ -n "${MAGISK_VER:-}" ] && _ofv4_probe_manager=magisk
    _ofv4_probe_guard_phase=unknown
    if [ -n "${OFV4_PROBE_GUARD_STATE_PATH:-}" ] && [ -r "$OFV4_PROBE_GUARD_STATE_PATH" ]; then
        _ofv4_probe_guard_phase=$(sed -n 's/^phase=//p' "$OFV4_PROBE_GUARD_STATE_PATH" 2>/dev/null | head -1)
        [ -n "$_ofv4_probe_guard_phase" ] || _ofv4_probe_guard_phase=state-present-phase-unknown
    fi
    _ofv4_probe_detail=${2:-}
    # Keep only a tiny, path-filtered mount summary; never dump the full mount table.
    _ofv4_probe_mount_summary=unavailable
    if [ -r /proc/self/mountinfo ]; then
        _ofv4_probe_mount_summary=$(awk '$5=="/system/fonts" || $5=="/product/fonts" || $5=="/system_ext/fonts" || $5=="/vendor/fonts" { if (n++) printf ";"; printf "%s", $5 }' /proc/self/mountinfo 2>/dev/null)
        [ -n "$_ofv4_probe_mount_summary" ] || _ofv4_probe_mount_summary=no-target-mountpoint-line
    fi
    _ofv4_probe_bytes=0
    [ -f "$OFV4_PROBE_LOG" ] && _ofv4_probe_bytes=$(wc -c < "$OFV4_PROBE_LOG" 2>/dev/null)
    case "$_ofv4_probe_bytes" in ''|*[!0-9]*) _ofv4_probe_bytes=0 ;; esac
    if [ "$_ofv4_probe_bytes" -ge "$OFV4_PROBE_MAX_BYTES" ]; then
        rm -f "$OFV4_PROBE_LOG.1" 2>/dev/null
        mv "$OFV4_PROBE_LOG" "$OFV4_PROBE_LOG.1" 2>/dev/null || : > "$OFV4_PROBE_LOG"
    fi
    _ofv4_probe_line="{\"schema\":\"omnifont.boot-probe.v1\",\"event\":$(_ofv4_probe_q "$_ofv4_probe_stage"),\"detail\":$(_ofv4_probe_q "$_ofv4_probe_detail"),\"boot_guard_phase\":$(_ofv4_probe_q "$_ofv4_probe_guard_phase"),\"epoch\":$_ofv4_probe_epoch,\"uptime_seconds\":$(_ofv4_probe_q "$_ofv4_probe_uptime"),\"boot_id\":$(_ofv4_probe_q "$_ofv4_probe_boot_id"),\"mount_namespace\":$(_ofv4_probe_q "$_ofv4_probe_namespace"),\"manager_hint\":$(_ofv4_probe_q "$_ofv4_probe_manager"),\"sys_boot_completed\":$(_ofv4_probe_q "$_ofv4_probe_boot_completed"),\"bootanim\":$(_ofv4_probe_q "$_ofv4_probe_bootanim"),\"font_mountpoints\":$(_ofv4_probe_q "$_ofv4_probe_mount_summary")}"
    printf '%s\n' "$_ofv4_probe_line" >> "$OFV4_PROBE_LOG" 2>/dev/null || return 0
    chmod 0600 "$OFV4_PROBE_LOG" 2>/dev/null || true
    return 0
}
case "${1:-}" in
    enable) ofv4_probe_enable ;;
    disable) ofv4_probe_disable ;;
    status) ofv4_probe_status ;;
    clear) ofv4_probe_clear ;;
    record) ofv4_probe_record "${2:-unknown}" ;;
    font-snapshot) ofv4_probe_font_snapshot "${2:-manual}" ;;
esac
