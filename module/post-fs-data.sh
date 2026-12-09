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

LOG="$MODDIR/omnifont.log"
[ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 65536 ] && mv -f "$LOG" "$LOG.old" 2>/dev/null

# 1. 上次没提交 → 回滚
sh "$MODDIR/engine/boot-guard.sh" check 2>/dev/null

# 2. 本次开始
sh "$MODDIR/engine/boot-guard.sh" start 2>/dev/null

# 3. 执行挂载
sh "$MODDIR/engine/mount-engine.sh" 2>/dev/null

exit 0
