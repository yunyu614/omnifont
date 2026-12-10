#!/system/bin/sh
# OmniFont - 独立更新恢复器
# 放在 safety/，在线更新不会替换该目录；用于 post-fs-data 早期恢复中断更新。

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}
TXN="$MODDIR/safety/update-txn"
LOG="$MODDIR/omnifont.log"
log() { echo "[$(date '+%m-%d %H:%M:%S')] update-recover: $*" >> "$LOG" 2>/dev/null; }

[ -f "$TXN" ] || exit 0
phase=$(sed -n 's/^phase=//p' "$TXN" 2>/dev/null | head -1)
[ "$phase" = "switching" ] || exit 0

BK=$(sed -n 's/^backup=//p' "$TXN" 2>/dev/null | head -1)
case "$BK" in
    "$MODDIR"/safety/update-backup-*) ;;
    *) log "拒绝恢复：备份路径不在 safety 目录"; touch "$MODDIR/disable" 2>/dev/null; exit 1 ;;
esac
[ -d "$BK" ] || { log "备份目录缺失，禁用模块避免继续加载半更新代码"; touch "$MODDIR/disable" 2>/dev/null; exit 1; }

log "发现未完成更新，开始从 $(basename "$BK") 恢复"
FAIL=0
for d in bin core engine font mount adapters webroot; do
    [ -d "$BK/$d" ] || { log "备份缺少目录 $d"; FAIL=1; continue; }
    rm -rf "$MODDIR/$d" 2>/dev/null
    cp -a "$BK/$d" "$MODDIR/" 2>/dev/null || { log "恢复目录失败 $d"; FAIL=1; }
done
[ -f "$BK/module.prop" ] && cp -p "$BK/module.prop" "$MODDIR/module.prop" 2>/dev/null || FAIL=1
for f in "$BK"/*.sh; do
    [ -f "$f" ] || continue
    cp -p "$f" "$MODDIR/$(basename "$f")" 2>/dev/null || FAIL=1
done

if [ -f "$BK/safety/recover-update.sh" ]; then
    cp -p "$BK/safety/recover-update.sh" "$MODDIR/safety/recover-update.sh.tmp" 2>/dev/null &&
        mv -f "$MODDIR/safety/recover-update.sh.tmp" "$MODDIR/safety/recover-update.sh" 2>/dev/null || FAIL=1
elif [ -f "$BK/.no-recover-update" ]; then
    rm -f "$MODDIR/safety/recover-update.sh" 2>/dev/null
fi
# post-fs-data 最后原子恢复：在所有目录和辅助脚本恢复完成前，保留当前可重复执行的恢复入口。
if [ -f "$BK/post-fs-data.sh" ]; then
    cp -p "$BK/post-fs-data.sh" "$MODDIR/post-fs-data.sh.tmp" 2>/dev/null &&
        mv -f "$MODDIR/post-fs-data.sh.tmp" "$MODDIR/post-fs-data.sh" 2>/dev/null || FAIL=1
fi

for f in module.prop post-fs-data.sh service.sh uninstall.sh; do
    [ -s "$MODDIR/$f" ] || { log "恢复复核缺少 $f"; FAIL=1; }
done
for d in bin core engine font mount adapters webroot; do
    [ -d "$MODDIR/$d" ] || { log "恢复复核缺少目录 $d"; FAIL=1; }
done

if [ "$FAIL" = "0" ]; then
    printf 'phase=recovered\ntime=%s\nbackup=%s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$BK" > "$TXN.tmp" 2>/dev/null &&
        mv -f "$TXN.tmp" "$TXN" 2>/dev/null
    chmod 755 "$MODDIR"/*.sh "$MODDIR"/bin/*.sh "$MODDIR"/engine/*.sh 2>/dev/null
    log "更新中断恢复完成"
    exit 0
fi

log "恢复失败，禁用模块以避免继续执行不完整代码"
touch "$MODDIR/disable" 2>/dev/null
exit 1
