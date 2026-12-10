#!/system/bin/sh
# Explicit, bounded, read-only export of discovered Android font XML sources.
# Source contents are emitted only when the user invokes profile-dump.
# Requires profile-inspect.sh and profile-report.sh helpers to be sourced.

_ofv4_json_file_contents() {
    file=$1
    printf '"'
    awk '
      BEGIN { first = 1 }
      {
        if (!first) printf "\\n"
        first = 0
        for (i = 1; i <= length($0); i++) {
          c = substr($0, i, 1)
          if (c == "\\") printf "\\\\"
          else if (c == "\"") printf "\\\""
          else if (c == "\t") printf "\\t"
          else if (c == "\r") printf "\\r"
          else {
            encoded = 0
            for (n = 1; n < 32; n++) {
              if (c == sprintf("%c", n)) {
                printf "\\u%04x", n
                encoded = 1
                break
              }
            }
            if (!encoded) printf "%s", c
          }
        }
      }
    ' "$file"
    last_byte=$(tail -c 1 "$file" 2>/dev/null | od -An -tu1 | tr -d ' ')
    [ "$last_byte" = 10 ] && printf '\\n'
    printf '"'
}

# Read-only FontManagerService dump. Never invoke update/clear/restart operations.
# Stream through a strict cap before storing output in shell memory.
ofv4_runtime_font_config_capture() {
    limit=${OFV4_RUNTIME_FONT_DUMP_MAX_BYTES:-2097152}
    case "$limit" in ''|*[!0-9]*) limit=2097152 ;; esac
    [ "$limit" -le 2097152 ] || limit=2097152
    if [ -n "${OFV4_RUNTIME_FONT_DUMP_PATH:-}" ]; then
        [ -r "$OFV4_RUNTIME_FONT_DUMP_PATH" ] || return 1
        cat "$OFV4_RUNTIME_FONT_DUMP_PATH" 2>/dev/null
    elif command -v cmd >/dev/null 2>&1; then
        cmd font dump 2>/dev/null
    else
        return 1
    fi | awk -v max="$limit" '
      BEGIN { total = 0; truncated = 0; first = 1 }
      {
        line = $0
        need = length(line) + (first ? 0 : 1)
        if (total >= max) { truncated = 1; exit }
        available = max - total
        if (need > available) {
          if (available > 0) printf "%s", substr(line, 1, available)
          truncated = 1
          exit
        }
        if (!first) printf "\\n"
        printf "%s", line
        total += need
        first = 0
      }
      END { if (truncated) printf "\\n[OMNIFONT_RUNTIME_DUMP_TRUNCATED]" }
    '
}

# Compact read-only endpoint for WebUI. Avoid returning the full XML inventory
# when the caller only needs the current FontManagerService dump.
ofv4_runtime_font_config_json() {
    runtime_dump=$(ofv4_runtime_font_config_capture 2>/dev/null || true)
    runtime_status=unavailable
    runtime_truncated=false
    [ -n "$runtime_dump" ] && runtime_status=service-config-observed
    case "$runtime_dump" in *"[OMNIFONT_RUNTIME_DUMP_TRUNCATED]"*) runtime_truncated=true ;; esac
    runtime_bytes=$(printf '%s' "$runtime_dump" | wc -c | tr -d ' ')
    case "$runtime_bytes" in ''|*[!0-9]*) runtime_bytes=0 ;; esac
    printf '{"schema":"omnifont.runtime-font-config.v1","read_only":true,"status":'
    _ofv4_json_string "$runtime_status"
    printf ',"truncated":%s,"size_bytes":%s,"text":' "$runtime_truncated" "$runtime_bytes"
    if [ "$runtime_status" = service-config-observed ]; then
        _ofv4_json_string "$runtime_dump"
    else
        printf 'null'
    fi
    printf '}\\n'
}

ofv4_profile_dump_json() {
    max_file=${OFV4_PROFILE_DUMP_MAX_FILE_BYTES:-4194304}
    max_total=${OFV4_PROFILE_DUMP_MAX_TOTAL_BYTES:-12582912}
    case "$max_file" in ''|*[!0-9]*) max_file=4194304 ;; esac
    case "$max_total" in ''|*[!0-9]*) max_total=12582912 ;; esac
    [ "$max_file" -le 4194304 ] || max_file=4194304
    [ "$max_total" -le 12582912 ] || max_total=12582912
    total=0
    first=true
    runtime_dump=$(ofv4_runtime_font_config_capture 2>/dev/null || true)
    runtime_status=unavailable
    runtime_truncated=false
    [ -n "$runtime_dump" ] && runtime_status=service-config-observed
    case "$runtime_dump" in *"[OMNIFONT_RUNTIME_DUMP_TRUNCATED]"*) runtime_truncated=true ;; esac
    runtime_bytes=$(printf '%s' "$runtime_dump" | wc -c | tr -d ' ')
    case "$runtime_bytes" in ''|*[!0-9]*) runtime_bytes=0 ;; esac
    printf '{"schema":"omnifont.profile-dump.v1","read_only":true,"sources":['
    old_ifs=$IFS
    IFS=';'
    set -f
    for file in ${OFV4_FONT_CONFIGS:-}; do
        [ -n "$file" ] || continue
        [ "$first" = true ] || printf ','
        printf '{"path":'
        _ofv4_json_string "$file"
        if [ ! -f "$file" ] || [ ! -r "$file" ]; then
            printf ',"status":"unreadable","sha256":null,"xml":null}'
        else
            size=$(wc -c < "$file" 2>/dev/null | tr -d ' ')
            case "$size" in ''|*[!0-9]*) size=0 ;; esac
            hash=$(_ofv4_sha256 "$file")
            if [ "$size" -gt "$max_file" ]; then
                printf ',"status":"too-large","size_bytes":%s,"sha256":' "$size"
                _ofv4_json_string "$hash"
                printf ',"xml":null}'
            elif [ $((total + size)) -gt "$max_total" ]; then
                printf ',"status":"total-limit","size_bytes":%s,"sha256":' "$size"
                _ofv4_json_string "$hash"
                printf ',"xml":null}'
            else
                printf ',"status":"included","size_bytes":%s,"sha256":' "$size"
                _ofv4_json_string "$hash"
                printf ',"xml":'
                _ofv4_json_file_contents "$file"
                printf '}'
                total=$((total + size))
            fi
        fi
        first=false
    done
    set +f
    IFS=$old_ifs
    printf '],"included_bytes":%s,"runtime_font_config":{"status":' "$total"
    _ofv4_json_string "$runtime_status"
    printf ',"truncated":%s,"size_bytes":%s,"text":' "$runtime_truncated" "$runtime_bytes"
    if [ "$runtime_status" = service-config-observed ]; then
        _ofv4_json_string "$runtime_dump"
    else
        printf 'null'
    fi
    printf '},"limits":{"per_file_bytes":%s,"total_bytes":%s,"runtime_dump_bytes":2097152}}\n' "$max_file" "$max_total"
}

# One-shot evidence bundle: profile metadata/inventory plus explicitly requested XML.
ofv4_profile_bundle_json() {
    printf '{"schema":"omnifont.profile-bundle.v1","read_only":true,"profile":'
    ofv4_profile_report_json
    printf ',"configuration_dump":'
    ofv4_profile_dump_json
    printf '}\n'
}
