#!/system/bin/sh
# OmniFont - late_start：等待 boot_completed 清除开机标记
# 若 post-fs-data 因 /data 未就绪没挂上，这里兜底再挂一次

MODDIR=$(cd "${0%/*}" 2>/dev/null && pwd || pwd)
BOOTFLAG="$MODDIR/config/booting"
LOG="$MODDIR/omnifont.log"

log() { echo "[$(date '+%H:%M:%S')] $*" >> "$LOG" 2>/dev/null; }

# 等系统起完（最多 180 秒）
i=0
while [ $i -lt 90 ]; do
    [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] && break
    sleep 2
    i=$((i+1))
done

if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; then
    # 起来即视为成功，清掉保护标记
    [ -f "$BOOTFLAG" ] && rm -f "$BOOTFLAG" && log "boot_completed，清除开机标记"

    # 兜底：若启动时没挂上（无 slot_count 或为 0），再试一次
    SC=$(cat "$MODDIR/config/slot_count" 2>/dev/null || echo 0)
    if [ "$SC" = "0" ] && [ -f "$MODDIR/config/current" ]; then
        log "late_start 兜底挂载"
        sh "$MODDIR/bin/mount.sh" >> "$LOG" 2>&1
    fi
fi
exit 0
