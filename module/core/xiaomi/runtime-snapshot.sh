#!/system/bin/sh
# Read-only service snapshot. Config and named fallback chain are not glyph proof.
MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/../.." && pwd)}
LIMIT=1048576
MARKER=OMNIFONT_FONT_COMMAND_COMPLETED_V1
. "$MODDIR/core/xiaomi/evidence-context.sh" || exit 1
PROC_ROOT=${OFX_PROC_ROOT:-/proc}
PID=${OFX_SYSTEM_SERVER_PID:-$(ofxe_pid)}
CONTEXT_BEFORE=$(ofxe_context "$PROC_ROOT" "$PID" 2>/dev/null) || CONTEXT_BEFORE=

q() { sh "$MODDIR/core/jstr.sh" "$1"; }
probe() {
    label=$1; shift
    status=unavailable; text=
    if command -v timeout >/dev/null 2>&1 && command -v cmd >/dev/null 2>&1; then
        output=$({ timeout 3 cmd font "$@" 2>/dev/null && printf '\n%s\n' "$MARKER"; } | head -c "$((LIMIT + 1))")
        bytes=$(printf '%s' "$output" | wc -c | tr -d '[:space:]')
        # Reserve enough room for both separator and the marker. Never publish
        # a partial or failed capture as if it were the complete family chain.
        suffix="
$MARKER"
        if [ "$bytes" -gt "$((LIMIT - 1 + ${#suffix}))" ]; then
            status=too-large
        else
            case "$output" in
                *"$suffix")
                    text=${output%"$suffix"}
                    if [ -n "$text" ]; then status=observed; else status=empty; fi
                    ;;
                *)
                    if [ "$bytes" -ge "$LIMIT" ]; then status=too-large; else status=command-failed; fi
                    ;;
            esac
        fi
    fi
    printf '{"probe":'; q "$label"
    printf ',"status":'; q "$status"
    printf ',"text":'
    if [ "$status" = observed ]; then q "$text"; else printf null; fi
    printf '}'
}

printf '{"schema":"omnifont.xiaomi-runtime-snapshot.v1","read_only":true,"glyph_selection_verified":false,"captured_at":'
q "$(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null)"
printf ',"build_fingerprint":'; q "$(getprop ro.build.fingerprint 2>/dev/null)"
printf ',"probes":['
probe font-update-status status
printf ','
probe service-config dump
printf ','
probe named-fallback-chain dump sans-serif
CONTEXT_AFTER=$(ofxe_context "$PROC_ROOT" "$PID" 2>/dev/null) || CONTEXT_AFTER=
printf '],"observation_context":'
if [ -n "$CONTEXT_BEFORE" ] && [ "$CONTEXT_BEFORE" = "$CONTEXT_AFTER" ]; then
    q "$CONTEXT_BEFORE"
else
    printf null
fi
printf '}\n'
