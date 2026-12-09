#!/system/bin/sh
# OmniFont - 开机挂载 + bootloop 保护

MODDIR=$(cd "${0%/*}" 2>/dev/null && pwd || pwd)
CONF="$MODDIR/config/current"
BOOTFLAG="$MODDIR/config/booting"
LOG="$MODDIR/omnifont.log"

log() { echo "[$(date '+%H:%M:%S')] $*" >> "$LOG" 2>/dev/null; }

[ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 65536 ] && mv -f "$LOG" "$LOG.old" 2>/dev/null

# ---------- 开机保护 ----------
if [ -f "$BOOTFLAG" ]; then
    log "上次开机未完成，自动撤回字体"
    mv -f "$CONF" "$MODDIR/config/current.disabled" 2>/dev/null
    rm -rf "$MODDIR/system/fonts" 2>/dev/null
    rm -f "$BOOTFLAG"
    exit 0
fi

[ -f "$CONF" ] || exit 0

mkdir -p "$MODDIR/config"
date '+%s' > "$BOOTFLAG" 2>/dev/null

# ---------- 挂载 ----------
# mount.sh 内部会先检测「管理器是否已经用 magic mount 挂好」，
# 已挂好就不再 bind，避免和管理器抢挂载点。
sh "$MODDIR/bin/mount.sh" >> "$LOG" 2>&1
exit 0
