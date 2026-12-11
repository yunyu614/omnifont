#!/system/bin/sh
# OmniFont - post-mount
#
# 管理器完成模块 system/ 映射之后执行。
# 职责：等目标路径就绪 → 校验挂载 → 通知 boot-guard。
#
# 注意：并非所有管理器都会执行 post-mount。
# 脚本必须幂等，且不依赖"一定被调用"。

MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=$(pwd)
LOG="$MODDIR/omnifont.log"
    . "$MODDIR/core/v4/boot-probe.sh" 2>/dev/null
    ofv4_probe_record post-mount-entry
log() { echo "[$(date '+%m-%d %H:%M')] $*" >> "$LOG" 2>/dev/null; }

# Never let the legacy planner or boot-guard mutate/accept the K100PM overlay.
if ! . "$MODDIR/core/xiaomi/legacy-boot-gate.sh" 2>/dev/null || ! ofx_legacy_boot_allowed; then
    ofv4_probe_record legacy-font-engine-locked
    exit 0
fi

# 等 /data 与 /system 就绪（最多 60 秒）
i=0
while [ $i -lt 30 ]; do
    [ -d /data/system ] && [ -d /system/fonts ] && break
    sleep 2
    i=$((i + 1))
done

# 校验挂载结果
MODDIR="$MODDIR" sh "$MODDIR/engine/boot-guard.sh" verify 2>/dev/null
PROBE_PHASE=$(sed -n 's/^phase=//p' "$MODDIR/config/boot-state" 2>/dev/null | head -1)
ofv4_probe_record "post-mount-verify-phase-${PROBE_PHASE:-no-state}"
ofv4_probe_font_snapshot post-mount
log "post-mount 完成"
exit 0
