#!/system/bin/sh
# OmniFont - 挂载执行层
#
# 策略（跨管理器 / 跨 ROM）：
#   1. 生成式挂载：把用户字体写进 $MODDIR/system/fonts/<槽位名>，
#      由管理器（Magisk magic mount / KSU overlay / hybrid_mount 元模块）接管。
#      这是最通用的路径，不改 /system，所有管理器都认。
#   2. 运行期兜底：magic mount 还没生效时（比如刚 apply、或管理器不支持），
#      用 bind mount 直接挂，保证当前会话立刻生效。
#
# 用法: sh bin/mount.sh [--no-bind]

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
CONF="$MODDIR/config/current"
LOG="$MODDIR/omnifont.log"
SLOTDIR="$MODDIR/system/fonts"

NOBIND=0
[ "$1" = "--no-bind" ] && NOBIND=1

log() { echo "[$(date '+%H:%M:%S')] $*" >> "$LOG" 2>/dev/null; }
esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

[ -f "$CONF" ] || { log "无配置文件"; exit 1; }

FONT_NAME=$(cat "$CONF" 2>/dev/null | tr -d '\r\n ')
FONT="$MODDIR/fonts/$FONT_NAME"
[ -f "$FONT" ] || { log "字体不存在: $FONT_NAME"; exit 1; }

# 魔数校验
case "$(od -An -tx1 -N4 "$FONT" 2>/dev/null | tr -d ' \n')" in
    00010000|4f54544f|74746366|74727565) ;;
    *) log "魔数无效: $FONT_NAME"; exit 1 ;;
esac

EXT="${FONT_NAME##*.}"
case "$EXT" in
    ttf|TTF) SEXT=".ttf" ;;
    ttc|TTC) SEXT=".ttc" ;;
    otf|OTF) SEXT=".otf" ;;
    *) SEXT=".ttf" ;;
esac
ext_match() { case "$1" in *"$SEXT") return 0 ;; *) return 1 ;; esac; }

# 快速判断两文件是否同一内容（大小 + 首 4KB），避免整文件比对
same_file() {
    s1=$(stat -Lc %s "$1" 2>/dev/null || echo -1)
    s2=$(stat -Lc %s "$2" 2>/dev/null || echo -2)
    [ "$s1" = "$s2" ] || return 1
    h1=$(dd if="$1" bs=4096 count=1 2>/dev/null | md5sum 2>/dev/null | cut -d' ' -f1)
    h2=$(dd if="$2" bs=4096 count=1 2>/dev/null | md5sum 2>/dev/null | cut -d' ' -f1)
    [ "$h1" = "$h2" ]
}

# ---------- 1. 取本机可替换槽位 ----------
SLOT_JSON=$(sh "$MODDIR/bin/slots.sh" "$SEXT" 2>/dev/null)

# 替换范围：core（默认，只动正文主字体）| all（连衬线/等宽一起）
LEVEL=$(cat "$MODDIR/config/level" 2>/dev/null | tr -d ' \r\n')
[ -n "$LEVEL" ] || LEVEL=core

if [ "$LEVEL" = "all" ]; then
    SLOT_NAMES=$(printf '%s' "$SLOT_JSON" | tr '{' '\n' | grep -oE '"name":"[^"]*"' | sed 's/"name":"//; s/"$//')
else
    SLOT_NAMES=$(printf '%s' "$SLOT_JSON" | tr '{' '\n' | grep '"level":"core"' | grep -oE '"name":"[^"]*"' | sed 's/"name":"//; s/"$//')
fi

# ---------- 2. 生成式挂载目录 ----------
rm -rf "$SLOTDIR" 2>/dev/null
mkdir -p "$SLOTDIR" 2>/dev/null

GEN=0
BIND=0
MANAGED=0
for n in $SLOT_NAMES; do
    ext_match "$n" || continue

    # 生成副本（magic mount 用）
    if ln -sf "../fonts/$FONT_NAME" "$SLOTDIR/$n" 2>/dev/null; then
        GEN=$((GEN + 1))
    fi

    # 兜底 bind（当前会话立即生效）
    if [ "$NOBIND" = "0" ]; then
        p="/system/fonts/$n"
        [ -L "$p" ] && continue          # 软链槽位跟随目标，避免重复挂载
        [ -e "$p" ] || continue
        # 已经由管理器的 magic mount 换成用户字体 → 不必再 bind
        if same_file "$FONT" "$p"; then
            log "已由管理器接管: $n"
            MANAGED=$((MANAGED + 1))
            continue
        fi
        mount 2>/dev/null | grep -q " $p " && umount "$p" 2>/dev/null
        mount --bind "$FONT" "$p" 2>/dev/null && BIND=$((BIND + 1))
    fi
done

# ---------- 3. HyperOS overlay 链（有就顺带处理）----------
THEME=/data/system/theme/fonts/Roboto-Regular.ttf
if [ -e /system/fonts/MiSansVF_Overlay.ttf ] && [ -d /data/system/theme/fonts ]; then
    if [ -f "$THEME" ] && [ ! -L "$THEME" ] && [ ! -f "$MODDIR/backup/Roboto-Regular.ttf" ]; then
        mkdir -p "$MODDIR/backup"
        cp -f "$THEME" "$MODDIR/backup/Roboto-Regular.ttf" 2>/dev/null
    fi
    if [ "$NOBIND" = "0" ]; then
        mount 2>/dev/null | grep -q " $THEME " && umount "$THEME" 2>/dev/null
        mount --bind "$FONT" "$THEME" 2>/dev/null && BIND=$((BIND + 1))
    fi
fi

echo "$GEN" > "$MODDIR/config/slot_count" 2>/dev/null
echo "$BIND" > "$MODDIR/config/bind_count" 2>/dev/null
echo "$FONT_NAME" > "$MODDIR/config/applied" 2>/dev/null

log "挂载完成: $FONT_NAME 生成=$GEN 管理器=$MANAGED bind=$BIND"
printf '{"ok":true,"applied":%s,"slots":%s,"managed":%s,"binds":%s}\n' \
    "\"$(esc "$FONT_NAME")\"" "$GEN" "$MANAGED" "$BIND"
exit 0
