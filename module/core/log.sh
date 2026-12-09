#!/system/bin/sh
# OmniFont Core - 统一日志
#
# 用法：sh core/log.sh <level> <message> [context]
#   level: info|warn|error|debug
#
# 格式：[YYYY-MM-DD HH:MM:SS] [LEVEL] [context] message
# 轮转：单文件 > 256 KB 时归档为 .old（只保留一份）

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}
LOG="$MODDIR/omnifont.log"
MAX=262144

LEVEL=$(printf '%s' "$1" | tr 'a-z' 'A-Z')
[ -n "$LEVEL" ] || LEVEL=INFO
CTX="$3"
MSG="$2"

[ -n "$MSG" ] || exit 0

# 轮转
if [ -f "$LOG" ]; then
    SZ=$(wc -c < "$LOG" 2>/dev/null || echo 0)
    [ "$SZ" -gt "$MAX" ] 2>/dev/null && mv -f "$LOG" "$LOG.old" 2>/dev/null
fi

if [ -n "$CTX" ]; then
    printf '[%s] [%s] [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$LEVEL" "$CTX" "$MSG" >> "$LOG" 2>/dev/null
else
    printf '[%s] [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$LEVEL" "$MSG" >> "$LOG" 2>/dev/null
fi

# 同时写到 stderr（便于前台调试，不影响后台）
[ "$LEVEL" = "ERROR" ] && printf '%s\n' "$MSG" >&2 2>/dev/null
exit 0
