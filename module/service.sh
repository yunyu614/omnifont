#!/system/bin/sh
# OmniFont - service（late_start）
#
# 后台等开机完成 + SystemUI 存活 → boot-guard commit。
# 立刻返回，不阻塞开机序列。

MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=$(pwd)
export MODDIR

(
    sh "$MODDIR/engine/boot-guard.sh" commit 2>/dev/null
) &

exit 0
