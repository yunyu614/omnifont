#!/system/bin/sh
# Emit a machine-readable, read-only device profile inventory as JSON.
# Requires ofv4_profile_inventory and detection functions to have run.

ofv4_json_escape() {
    printf '%s' "$1" | awk '{
        if (NR > 1) printf "\\n";
        gsub(/\r/, "\\r");
        gsub(/\t/, "\\t");
        gsub(/\\/, "\\\\");
        gsub(/"/, "\\\"");
        printf "%s", $0
    }'
}

_ofv4_json_string() {
    escaped=$(ofv4_json_escape "$1")
    printf '"%s"' "$escaped"
}

_ofv4_json_string_array() {
    input=$1
    printf '['
    first=true
    old_ifs=$IFS
    IFS=';'
    set -f
    for item in $input; do
        [ "$first" = true ] || printf ','
        _ofv4_json_string "$item"
        first=false
    done
    set +f
    IFS=$old_ifs
    printf ']'
}

# Emit a bounded, shallow inventory of font files. This is metadata only:
# no font bytes are read or hashed. The caller may override candidate roots in tests.
ofv4_font_inventory_json() {
    printf '['
    first=true
    count=0
    max_entries=${OFV4_FONT_INVENTORY_LIMIT:-5000}
    case "$max_entries" in ''|*[!0-9]*) max_entries=5000 ;; esac
    [ "$max_entries" -le 50000 ] || max_entries=50000
    old_ifs=$IFS
    old_glob_state=0
    case $- in *f*) old_glob_state=1 ;; esac
    set +f
    IFS=';'
    for dir in ${OFV4_FONT_DIRS:-}; do
        [ -d "$dir" ] || continue
        for file in "$dir"/*; do
            [ -e "$file" ] || [ -L "$file" ] || continue
            case "$file" in
                *.ttf|*.TTF|*.otf|*.OTF|*.ttc|*.TTC|*.otc|*.OTC|*.woff|*.WOFF|*.woff2|*.WOFF2) ;;
                *) continue ;;
            esac
            count=$((count + 1))
            [ "$count" -le "$max_entries" ] || break
            basename=${file##*/}
            is_link=false
            [ -L "$file" ] && is_link=true
            exists=true
            [ -e "$file" ] || exists=false
            size=0
            if [ -f "$file" ]; then
                if command -v stat >/dev/null 2>&1; then
                    size=$(stat -L -c '%s' "$file" 2>/dev/null)
                elif command -v toybox >/dev/null 2>&1; then
                    size=$(toybox stat -L -c '%s' "$file" 2>/dev/null)
                fi
                case "$size" in ''|*[!0-9]*) size=0 ;; esac
            fi
            [ "$first" = true ] || printf ','
            resolved_path=
            if [ "$is_link" = true ] && [ "$exists" = true ] && command -v readlink >/dev/null 2>&1; then
                resolved_path=$(readlink -f "$file" 2>/dev/null)
            fi
            printf '{"path":'; _ofv4_json_string "$file"
            printf ',"basename":'; _ofv4_json_string "$basename"
            printf ',"resolved_path":'; _ofv4_json_string "$resolved_path"
            printf ',"exists":%s,"is_symlink":%s,"size_bytes":%s}' "$exists" "$is_link" "$size"
            first=false
        done
        [ "$count" -le "$max_entries" ] || break
    done
    IFS=$old_ifs
    [ "$old_glob_state" -eq 1 ] && set -f
    printf ']'
}

ofv4_profile_report_json() {
    printf '{'
    printf '"schema":"omnifont.profile-report.v1",'
    printf '"read_only":true,'
    printf '"device":{'
    printf '"manufacturer":'; _ofv4_json_string "${OFV4_BUILD_MANUFACTURER:-}"
    printf ',"device":'; _ofv4_json_string "${OFV4_BUILD_DEVICE:-}"
    printf ',"build_incremental":'; _ofv4_json_string "${OFV4_BUILD_INCREMENTAL:-}"
    printf ',"android_release":'; _ofv4_json_string "${OFV4_ANDROID_RELEASE:-}"
    printf ',"android_sdk":'; _ofv4_json_string "${OFV4_ANDROID_SDK:-}"
    printf '},'
    printf '"manager":{'
    printf '"name":'; _ofv4_json_string "${OFV4_MANAGER:-unknown}"
    printf ',"confidence":'; _ofv4_json_string "${OFV4_MANAGER_CONFIDENCE:-unknown}"
    printf ',"mount_provider":'; _ofv4_json_string "${OFV4_MOUNT_PROVIDER:-unknown}"
    printf ',"system_overlay":'; _ofv4_json_string "${OFV4_HAS_SYSTEM_OVERLAY:-unknown}"
    printf ',"metamodule":'; _ofv4_json_string "${OFV4_METAMODULE:-unknown}"
    printf ',"provider_id":'; _ofv4_json_string "${OFV4_PROVIDER_ID:-unknown}"
    printf ',"provider_declared_id":'; _ofv4_json_string "${OFV4_PROVIDER_DECLARED_ID:-unknown}"
    printf ',"provider_name":'; _ofv4_json_string "${OFV4_PROVIDER_NAME:-unknown}"
    printf ',"provider_version":'; _ofv4_json_string "${OFV4_PROVIDER_VERSION:-unknown}"
    printf ',"provider_version_code":'; _ofv4_json_string "${OFV4_PROVIDER_VERSION_CODE:-unknown}"
    printf ',"provider_validation":'; _ofv4_json_string "${OFV4_PROVIDER_VALIDATION:-unknown}"
    printf ',"provider_active":'; _ofv4_json_string "${OFV4_PROVIDER_ACTIVE:-unknown}"
    printf ',"provider_disabled":'; _ofv4_json_string "${OFV4_PROVIDER_DISABLED:-unknown}"
    printf ',"provider_skip_mount":'; _ofv4_json_string "${OFV4_PROVIDER_SKIP_MOUNT:-unknown}"
    printf ',"provider_remove_pending":'; _ofv4_json_string "${OFV4_PROVIDER_REMOVE_PENDING:-unknown}"
    printf ',"provider_mount_observed":'; _ofv4_json_string "${OFV4_PROVIDER_MOUNT_OBSERVED:-unknown}"
    printf ',"provider_evidence":'; _ofv4_json_string "${OFV4_PROVIDER_EVIDENCE:-}"
    printf '},'
    printf '"rom":{'
    printf '"family":'; _ofv4_json_string "${OFV4_ROM:-unknown}"
    printf ',"version":'; _ofv4_json_string "${OFV4_ROM_VERSION:-unknown}"
    printf ',"confidence":'; _ofv4_json_string "${OFV4_ROM_CONFIDENCE:-unknown}"
    printf ',"conflict":'; _ofv4_json_string "${OFV4_ROM_CONFLICT:-false}"
    printf ',"evidence":'; _ofv4_json_string_array "${OFV4_ROM_EVIDENCE:-}"
    printf ',"fingerprint":'; _ofv4_json_string "${OFV4_FINGERPRINT:-}"
    printf ',"miui_version_code":'; _ofv4_json_string "${OFV4_MIUI_VERSION_CODE:-}"
    printf ',"miui_version_name":'; _ofv4_json_string "${OFV4_MIUI_VERSION_NAME:-}"
    printf ',"hyperos_version_name":'; _ofv4_json_string "${OFV4_HYPEROS_VERSION_NAME:-}"
    printf ',"mi_device_mod":'; _ofv4_json_string "${OFV4_MI_DEVICE_MOD:-}"
    printf '},'
    printf '"font_configs":['
    first=true
    old_ifs=$IFS; IFS=';'; set -f
    for config in ${OFV4_FONT_CONFIGS:-}; do
        path=${config}
        hash=unavailable
        for pair in ${OFV4_FONT_CONFIG_HASHES:-}; do
            case "$pair" in "$path="*) hash=${pair#*=}; break ;; esac
        done
        [ "$first" = true ] || printf ','
        printf '{"path":'; _ofv4_json_string "$path"
        printf ',"sha256":'; _ofv4_json_string "$hash"
        printf '}'
        first=false
    done
    set +f; IFS=$old_ifs
    printf '],'
    printf '"font_directories":'; _ofv4_json_string_array "${OFV4_FONT_DIRS:-}"
    printf ',"font_inventory":'; ofv4_font_inventory_json
    printf ',"font_symlinks":'; _ofv4_json_string_array "${OFV4_FONT_LINKS:-}"
    printf ',"mountinfo":'; _ofv4_json_string "${OFV4_MOUNTINFO:-}"
    printf ',"mountinfo_status":'; _ofv4_json_string "${OFV4_MOUNTINFO_STATUS:-unavailable}"
    printf ',"mount_namespace":'; _ofv4_json_string "${OFV4_MOUNT_NAMESPACE:-unknown}"
    printf ',"boot_evidence":'; ofv4_boot_evidence_json
    printf ',"capability_note":"Inventory only; no compatibility or apply authorization is implied."'
    printf '}\n'
}
