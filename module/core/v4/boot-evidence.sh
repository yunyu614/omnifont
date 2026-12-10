#!/system/bin/sh
# Read-only boot/lifecycle evidence. Does not install hooks, write markers, or execute module scripts.

_ofv4_boot_prop() {
    if command -v getprop >/dev/null 2>&1; then
        getprop "$1" 2>/dev/null
    else
        printf ''
    fi
}

ofv4_boot_evidence_json() {
    manager=${OFV4_MANAGER:-unknown}
    boot_completed=$(_ofv4_boot_prop sys.boot_completed)
    dev_bootcomplete=$(_ofv4_boot_prop dev.bootcomplete)
    bootanim=$(_ofv4_boot_prop init.svc.bootanim)
    bootreason=$(_ofv4_boot_prop ro.boot.bootreason)
    bootmode=$(_ofv4_boot_prop ro.bootmode)
    sdk=$(_ofv4_boot_prop ro.build.version.sdk)
    uptime_path=${OFV4_UPTIME_PATH:-/proc/uptime}
    boot_id_path=${OFV4_BOOT_ID_PATH:-/proc/sys/kernel/random/boot_id}
    ns_path=${OFV4_MOUNT_NAMESPACE_PATH:-/proc/self/ns/mnt}
    uptime=unknown
    boot_id=unknown
    namespace=unknown
    if [ -r "$uptime_path" ]; then
        uptime=$(awk 'NR == 1 { printf "%.3f", $1; exit }' "$uptime_path" 2>/dev/null)
        [ -n "$uptime" ] || uptime=unknown
    fi
    if [ -r "$boot_id_path" ]; then
        IFS= read -r boot_id < "$boot_id_path" || true
        [ -n "$boot_id" ] || boot_id=unknown
    fi
    if [ -r "$ns_path" ] || [ -L "$ns_path" ]; then
        namespace=$(readlink "$ns_path" 2>/dev/null)
        [ -n "$namespace" ] || namespace=unknown
    fi
    phase=boot-phase-indeterminate
    if [ "$boot_completed" = 1 ] || [ "$dev_bootcomplete" = 1 ]; then
        phase=boot-completed-property-observed
    elif [ "$bootanim" = running ] || [ "$bootanim" = stopping ]; then
        phase=boot-animation-observed
    fi
    case "$manager" in
        magisk) lifecycle='post-fs-data-before-module-mount;late_start-service' ;;
        kernelsu) lifecycle='post-fs-data;metamodule-metamount-if-present;post-mount;service;boot-completed' ;;
        apatch) lifecycle='post-fs-data;post-mount;late_start-service;boot-completed' ;;
        *) lifecycle=unknown-manager-lifecycle ;;
    esac
    printf '{"schema":"omnifont.boot-evidence.v1","read_only":true'
    printf ',"manager":'; _ofv4_json_string "$manager"
    printf ',"phase_estimate":'; _ofv4_json_string "$phase"
    printf ',"phase_confidence":"low-property-derived"'
    printf ',"lifecycle_model":'; _ofv4_json_string "$lifecycle"
    printf ',"lifecycle_model_status":"documented-sequence-only-not-execution-proof"'
    printf ',"properties":{"sys.boot_completed":'; _ofv4_json_string "$boot_completed"
    printf ',"dev.bootcomplete":'; _ofv4_json_string "$dev_bootcomplete"
    printf ',"init.svc.bootanim":'; _ofv4_json_string "$bootanim"
    printf ',"ro.boot.bootreason":'; _ofv4_json_string "$bootreason"
    printf ',"ro.bootmode":'; _ofv4_json_string "$bootmode"
    printf ',"ro.build.version.sdk":'; _ofv4_json_string "$sdk"
    printf '},"boot_id":'; _ofv4_json_string "$boot_id"
    printf ',"uptime_seconds":'; _ofv4_json_string "$uptime"
    printf ',"mount_namespace":'; _ofv4_json_string "$namespace"
    printf ',"mountinfo_status":'; _ofv4_json_string "${OFV4_MOUNTINFO_STATUS:-unavailable}"
    printf ',"metamodule_marker":'; _ofv4_json_string "${OFV4_METAMODULE:-none}"
    printf ',"limitations":["This is a point-in-time snapshot, not a per-stage execution trace.","Property-derived phase is an estimate and does not prove a lifecycle hook ran.","Mount namespace and mountinfo describe only this collector process.","No manager scripts, metamodule hooks, services, or font operations are executed."]}'
    printf '}\n'
}
