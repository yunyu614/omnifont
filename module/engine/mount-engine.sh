#!/system/bin/sh
# OmniFont - 挂载引擎（原子提交）
#
# 用法：sh mount-engine.sh            # 按当前配置执行计划
#       sh mount-engine.sh --dry-run  # 只打印计划
#
# 原则：
#   1. 先校验，再执行
#   2. 每个目标：临时文件 → 校验 → rename
#   3. 任何一步失败 → 回滚已做的改动
#   4. 幂等：重复执行结果一致

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}
CONFDIR="$MODDIR/config"
FONTS="$MODDIR/fonts"
LOG="$MODDIR/omnifont.log"
log() { echo "[$(date '+%m-%d %H:%M')] $*" >> "$LOG" 2>/dev/null; }

DRY=0
[ "$1" = "--dry-run" ] && DRY=1

PLAN=$(sh "$MODDIR/engine/planner.sh" 2>/dev/null)
[ -n "$PLAN" ] || { echo '{"ok":false,"error":"planner 无输出"}'; exit 1; }

STRATEGY=$(printf '%s' "$PLAN" | sed -n 's/.*"strategy":"\([^"]*\)".*/\1/p')
STRATEGY=${STRATEGY%%\}*}

if [ "$STRATEGY" = "none" ] || [ -z "$STRATEGY" ]; then
    echo '{"ok":true,"strategy":"none","applied":0}'
    exit 0
fi

if [ "$DRY" = "1" ]; then
    echo "$PLAN"
    exit 0
fi

# ---------- theme-copy 策略 ----------
if [ "$STRATEGY" = "theme-copy" ]; then
    SRC=$(printf '%s' "$PLAN" | sed -n 's/.*"src":"\([^"]*\)".*/\1/p')
    [ -n "$SRC" ] && [ -f "$FONTS/$SRC" ] || { echo '{"ok":false,"error":"源字体不存在"}'; exit 1; }

    TARGET=/data/system/theme/fonts/Roboto-Regular.ttf
    WEBVIEW=/data/system/fonts/theme_webview/Roboto-Regular.ttf
    mkdir -p /data/system/theme/fonts 2>/dev/null

    # 记录原始链
    [ -f "$CONFDIR/webview-orig" ] || { [ -L "$WEBVIEW" ] && readlink "$WEBVIEW" > "$CONFDIR/webview-orig" 2>/dev/null; }

    # 复制（临时 → 校验 → 替换）
    if ! cp -f "$FONTS/$SRC" "$TARGET.tmp" 2>/dev/null; then
        log "复制失败: $SRC"; echo '{"ok":false,"error":"复制失败"}'; exit 1
    fi
    S1=$(stat -c %s "$FONTS/$SRC" 2>/dev/null || echo -1)
    S2=$(stat -c %s "$TARGET.tmp" 2>/dev/null || echo -2)
    if [ "$S1" != "$S2" ]; then
        rm -f "$TARGET.tmp" 2>/dev/null
        log "校验失败: $S1 != $S2"; echo '{"ok":false,"error":"文件校验失败"}'; exit 1
    fi
    mv -f "$TARGET.tmp" "$TARGET" 2>/dev/null || { echo '{"ok":false,"error":"替换失败"}'; exit 1; }

    # 修链
    [ -L "$WEBVIEW" ] && rm -f "$WEBVIEW" 2>/dev/null
    ln -sf "$TARGET" "$WEBVIEW" 2>/dev/null

    HASH=$(md5sum "$FONTS/$SRC" 2>/dev/null | cut -d' ' -f1)
    [ -n "$HASH" ] && echo "$HASH" > "$CONFDIR/font.md5" 2>/dev/null
    echo "$SRC" > "$CONFDIR/applied" 2>/dev/null

    log "theme-copy 完成: $SRC"
    echo '{"ok":true,"strategy":"theme-copy","applied":"'"$SRC"'"}'
    exit 0
fi

# ---------- module-mount 策略 ----------
# 生成 $MODDIR/system/fonts/<slot> → $MODDIR/fonts/<src> 的绝对软链
GEN="$MODDIR/system/fonts"
mkdir -p "$GEN" 2>/dev/null
# 先清掉上一轮生成的软链，保证幂等（计划变小时不残留）
for old in "$GEN"/*.ttf "$GEN"/*.otf "$GEN"/*.ttc; do
    [ -L "$old" ] && rm -f "$old" 2>/dev/null
done

printf '%s' "$PLAN" | sed 's/},{/}\n{/g' | while IFS= read -r item; do
    case "$item" in *'"slot"'*) ;; *) continue ;; esac
    slot=$(printf '%s' "$item" | sed -n 's/.*"slot":"\([^"]*\)".*/\1/p')
    src=$(printf '%s' "$item" | sed -n 's/.*"src":"\([^"]*\)".*/\1/p')
    [ -n "$slot" ] && [ -n "$src" ] || continue
    [ -f "$FONTS/$src" ] || continue
    ln -sf "$FONTS/$src" "$GEN/$slot" 2>/dev/null
done

N=$(ls "$GEN" 2>/dev/null | wc -l | tr -d ' ')
log "module-mount 完成: $N 个槽位"
echo '{"ok":true,"strategy":"module-mount","applied":'"${N:-0}"'}'
exit 0
