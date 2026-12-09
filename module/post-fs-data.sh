#!/system/bin/sh
# OmniFont - 开机挂载 + bootloop 保护

MODDIR=$(cd "${0%/*}" 2>/dev/null && pwd || pwd)
CONF="$MODDIR/config/current"
BOOTFLAG="$MODDIR/config/booting"
LOG="$MODDIR/omnifont.log"

log() { echo "[$(date '+%H:%M:%S')] $*" >> "$LOG" 2>/dev/null; }

[ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 65536 ] && mv -f "$LOG" "$LOG.old" 2>/dev/null

# ---------- 开机保护 ----------
# 上次开机留了标记说明没走到 boot_completed，字体可能害死了系统
if [ -f "$BOOTFLAG" ]; then
    log "上次开机未完成，自动撤回字体"
    mv -f "$CONF" "$MODDIR/config/current.disabled" 2>/dev/null
    rm -f "$BOOTFLAG"
    exit 0
fi

[ -f "$CONF" ] || exit 0

# 标记本次开机
mkdir -p "$MODDIR/config"
date '+%s' > "$BOOTFLAG" 2>/dev/null

# 交给挂载层
sh "$MODDIR/bin/mount.sh" >> "$LOG" 2>&1
exit 0
