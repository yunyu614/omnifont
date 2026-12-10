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

ofv4_profile_dump_json() {
    max_file=${OFV4_PROFILE_DUMP_MAX_FILE_BYTES:-4194304}
    max_total=${OFV4_PROFILE_DUMP_MAX_TOTAL_BYTES:-12582912}
    case "$max_file" in ''|*[!0-9]*) max_file=4194304 ;; esac
    case "$max_total" in ''|*[!0-9]*) max_total=12582912 ;; esac
    [ "$max_file" -le 4194304 ] || max_file=4194304
    [ "$max_total" -le 12582912 ] || max_total=12582912
    total=0
    first=true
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
    printf '],"included_bytes":%s,"limits":{"per_file_bytes":%s,"total_bytes":%s}}\n' "$total" "$max_file" "$max_total"
}

# One-shot evidence bundle: profile metadata/inventory plus explicitly requested XML.
ofv4_profile_bundle_json() {
    printf '{"schema":"omnifont.profile-bundle.v1","read_only":true,"profile":'
    ofv4_profile_report_json
    printf ',"configuration_dump":'
    ofv4_profile_dump_json
    printf '}\n'
}
