#!/system/bin/sh
# OmniFont - post-fs-data（系统极早期）
#
# 顺序：
#   1. boot-guard check：上次没走完就先回滚
#   2. boot-guard start：记录本次 boot_id
#   3. mount-engine：按计划挂载
#   4. 不阻塞：所有操作容错，绝不 exit 非 0
#
# 铁律：这个阶段 /data 可能还没解密。任何一步失败都吞掉。

MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=$(pwd)
export MODDIR
    . "$MODDIR/core/v4/boot-probe.sh" 2>/dev/null
    ofv4_probe_record post-fs-data-entry

LOG="$MODDIR/omnifont.log"
# 在线更新中途断电/进程被杀时，先用不参与更新的 safety 恢复器还原程序目录。
# 只在 switching 阶段执行，兼容旧版本已完成更新但尚无恢复器的设备。
if [ -f "$MODDIR/safety/update-txn" ]; then
    UPDATE_PHASE=$(sed -n 's/^phase=//p' "$MODDIR/safety/update-txn" 2>/dev/null | head -1)
    if [ "$UPDATE_PHASE" = "switching" ]; then
        if [ -f "$MODDIR/safety/recover-update.sh" ]; then
            sh "$MODDIR/safety/recover-update.sh" 2>/dev/null || {
                echo "[$(date '+%m-%d %H:%M')] update recovery failed; skip font engine this boot" >> "$LOG" 2>/dev/null
                exit 0
            }
        else
            echo "[$(date '+%m-%d %H:%M')] interrupted update has no recovery helper; skip font engine" >> "$LOG" 2>/dev/null
            touch "$MODDIR/disable" 2>/dev/null
            exit 0
        fi
    fi
fi
[ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 65536 ] && mv -f "$LOG" "$LOG.old" 2>/dev/null

# Never let the legacy planner or boot-guard mutate/accept the K100PM overlay.
if ! . "$MODDIR/core/xiaomi/legacy-boot-gate.sh" 2>/dev/null || ! ofx_legacy_boot_allowed; then
    ofv4_probe_record legacy-font-engine-locked
    exit 0
fi

# 1. 上次没提交 → 回滚
sh "$MODDIR/engine/boot-guard.sh" check 2>/dev/null

# 2. 本次开始
sh "$MODDIR/engine/boot-guard.sh" start 2>/dev/null

# 3. 执行挂载
# 手动模式（config/manual 存在）：用户在 system/fonts 里放了真文件，
# 不让 mount-engine 用 planner 覆盖。用于覆盖系统本身就是软链的槽位
# （HyperOS 的 /system/fonts/MiSansVF.ttf -> /product/fonts/...）。
if [ -f "$MODDIR/config/manual" ]; then
    echo "[$(date '+%m-%d %H:%M')] manual mode: skip mount-engine" >> "$MODDIR/omnifont.log" 2>/dev/null
    ofv4_probe_record post-fs-data-manual-mode-skip
    exit 0
fi
sh "$MODDIR/engine/mount-engine.sh" 2>/dev/null
PROBE_PHASE=$(sed -n 's/^phase=//p' "$MODDIR/config/boot-state" 2>/dev/null | head -1)
ofv4_probe_record "mount-engine-returned-phase-${PROBE_PHASE:-no-state}"

exit 0
