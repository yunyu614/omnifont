#!/system/bin/sh
# OmniFont - service（late_start 兜底）
#
# 职责：等 boot_completed 后清开机标记（标记能清 = 字体没害死系统）。
# 全部在后台子 shell 里做，立刻返回，绝不阻塞开机序列。

MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=$(pwd)

(
    CONFDIR="$MODDIR/config"
    LOG="$MODDIR/omnifont.log"
    log() { echo "[$(date '+%m-%d %H:%M')] $*" >> "$LOG" 2>/dev/null; }

    i=0
    while [ $i -lt 60 ]; do
        [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] && break
        sleep 2
        i=$((i + 1))
    done
    [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] || { log "等待开机超时，保留标记"; exit 0; }

    rm -f "$CONFDIR/booting" 2>/dev/null
    echo "ok" > "$CONFDIR/boot-ok" 2>/dev/null
    log "开机完成"
) &

exit 0
