#!/system/bin/sh
# Emit a machine-readable, read-only device profile inventory as JSON.
# Requires ofv4_profile_inventory and detection functions to have run.

ofv4_json_escape() {
    printf '%s' "$1" | awk '{
        if (NR > 1) printf "\\n";
        gsub(/\\r/, "\\r");
        gsub(/\\t/, "\\t");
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
    printf ',"font_symlinks":'; _ofv4_json_string_array "${OFV4_FONT_LINKS:-}"
    printf ',"mountinfo":'; _ofv4_json_string "${OFV4_MOUNTINFO:-}"
    printf ',"capability_note":"Inventory only; no compatibility or apply authorization is implied."'
    printf '}\n'
}
