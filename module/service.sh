#!/system/bin/sh
# OmniFont - service（late_start）
#
# 后台等开机完成 + SystemUI 存活 → boot-guard commit。
# 立刻返回，不阻塞开机序列。

MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=$(pwd)
export MODDIR
    . "$MODDIR/core/v4/boot-probe.sh" 2>/dev/null
    ofv4_probe_record service-entry

# Never let the legacy planner or boot-guard mutate/accept the K100PM overlay.
if ! . "$MODDIR/core/xiaomi/legacy-boot-gate.sh" 2>/dev/null || ! ofx_legacy_boot_allowed; then
    ofv4_probe_record legacy-font-engine-locked
    exit 0
fi

(
    # 部分 Root 管理器不保证调用 post-mount.sh。
    # 在 late_start 再做一次幂等 verify，避免 boot-state 永远停在 booting。
    if [ -f "$MODDIR/config/boot-state" ]; then
        sh "$MODDIR/engine/boot-guard.sh" verify 2>/dev/null
        sh "$MODDIR/engine/boot-guard.sh" commit 2>/dev/null
        PROBE_PHASE=$(sed -n 's/^phase=//p' "$MODDIR/config/boot-state" 2>/dev/null | head -1)
        sh "$MODDIR/core/v4/boot-probe.sh" record "service-commit-phase-${PROBE_PHASE:-no-state}"
        sh "$MODDIR/core/v4/boot-probe.sh" font-snapshot service-commit
    fi
) &

exit 0
