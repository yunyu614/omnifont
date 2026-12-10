#!/system/bin/sh
# OmniFont v4 command entry. Only read-only commands are enabled.
MODDIR=${0%/*}
. "$MODDIR/manager-detect.sh"
. "$MODDIR/rom-detect.sh"
. "$MODDIR/manager-capabilities.sh"
. "$MODDIR/profile-inspect.sh"
. "$MODDIR/profile-report.sh"
. "$MODDIR/boot-evidence.sh"
. "$MODDIR/boot-probe.sh"
. "$MODDIR/profile-dump.sh"
. "$MODDIR/backend-contract.sh"

ofv4_usage() {
    echo "OmniFont v4"
    echo "Usage: sh cli.sh {diagnose|inspect|profile-report|profile-dump|profile-bundle|boot-evidence|probe-enable|probe-disable|probe-status|probe-report|probe-clear|xiaomi-profile|xiaomi-plan|xiaomi-apply|xiaomi-restore|plan|apply}"
}

case "${1:-diagnose}" in
    diagnose)
        exec sh "$MODDIR/diagnose.sh"
        ;;
    inspect)
        ofv4_detect_manager
        ofv4_detect_rom
        ofv4_detect_manager_capabilities
        ofv4_profile_inventory
        printf 'manager=%s\nmanager_confidence=%s\nrom=%s\nrom_version=%s\nrom_confidence=%s\nrom_evidence=%s\nandroid_sdk=%s\n' \
            "$OFV4_MANAGER" "$OFV4_MANAGER_CONFIDENCE" "$OFV4_ROM" "$OFV4_ROM_VERSION" "${OFV4_ROM_CONFIDENCE:-none}" "${OFV4_ROM_EVIDENCE:-none}" "$OFV4_ANDROID_SDK"
        printf 'mount_provider=%s\nsystem_overlay=%s\nmetamodule=%s\n' \
            "$OFV4_MOUNT_PROVIDER" "$OFV4_HAS_SYSTEM_OVERLAY" "$OFV4_METAMODULE"
        printf 'font_configs=%s\nfont_directories=%s\nfont_symlinks=%s\n' \
            "${OFV4_FONT_CONFIGS:-none}" "${OFV4_FONT_DIRS:-none}" "${OFV4_FONT_LINKS:-none}"
        ;;
    profile-report)
        ofv4_detect_manager
        ofv4_detect_rom
        ofv4_detect_manager_capabilities
        ofv4_profile_inventory
        ofv4_profile_report_json
        ;;
    profile-dump)
        ofv4_profile_inventory
        ofv4_profile_dump_json
        ;;
    runtime-font-config)
        ofv4_runtime_font_config_json
        ;;
    xiaomi-profile)
        exec sh "$MODDIR/../xiaomi/profile.sh" report
        ;;
    xiaomi-plan)
        exec sh "$MODDIR/../xiaomi/profile.sh" plan
        ;;
    xiaomi-apply)
        exec sh "$MODDIR/../xiaomi/apply.sh" apply
        ;;
    xiaomi-restore)
        exec sh "$MODDIR/../xiaomi/apply.sh" restore
        ;;
    boot-evidence)
        ofv4_detect_manager
        ofv4_profile_inventory
        ofv4_boot_evidence_json
        ;;
    profile-bundle)
        ofv4_detect_manager
        ofv4_detect_rom
        ofv4_detect_manager_capabilities
        ofv4_profile_inventory
        ofv4_profile_bundle_json
        ;;
    probe-enable)
        ofv4_probe_enable >/dev/null && printf '{"ok":true,"enabled":true}\n'
        ;;
    probe-disable)
        ofv4_probe_disable >/dev/null && printf '{"ok":true,"enabled":false}\n'
        ;;
    probe-status) ofv4_probe_status_json ;;
    probe-report) ofv4_probe_report ;;
    probe-report-json) ofv4_probe_report_json ;;
    probe-clear) ofv4_probe_clear >/dev/null && printf '{"ok":true,"cleared":true}\n' ;;
    plan)
        ofv4_backend_result false PROFILE_PLAN_NOT_IMPLEMENTED "Only read-only inspection is enabled in this build"
        exit 2
        ;;
    apply)
        ofv4_backend_apply
        exit 2
        ;;
    *)
        ofv4_usage
        exit 2
        ;;
esac
