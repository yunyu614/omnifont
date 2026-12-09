#!/system/bin/sh
# OmniFont - 挂载计划生成
#
# 输入：config/current、config/cjk、config/latin、config/level
# 输出：JSON
#   {"ok":true,"strategy":"theme-copy|module-mount","level":"core","targets":[...],"skipped":[...]}
#
# strategy 由 ROM Adapter 决定：
#   HyperOS / MIUI → theme-copy（复制到 /data/system/theme/fonts，SystemUI 从 theme_webview 读）
#   AOSP / 其他    → module-mount（写 $MODDIR/system/fonts 软链，管理器 magic mount 接管）

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}
CONFDIR="$MODDIR/config"
FONTS="$MODDIR/fonts"

rom_type=$(sh "$MODDIR/engine/detector.sh" rom 2>/dev/null)
level=""
[ -f "$CONFDIR/level" ] && level=$(cat "$CONFDIR/level" 2>/dev/null | tr -d ' \r\n')
[ -n "$level" ] || level="core"

cur=""; cjk=""; latin=""
[ -f "$CONFDIR/current" ] && cur=$(cat "$CONFDIR/current" 2>/dev/null | tr -d ' \r\n')
[ -f "$CONFDIR/cjk" ] && cjk=$(cat "$CONFDIR/cjk" 2>/dev/null | tr -d ' \r\n')
[ -f "$CONFDIR/latin" ] && latin=$(cat "$CONFDIR/latin" 2>/dev/null | tr -d ' \r\n')

# 无任何配置 → 空计划
if [ -z "$cur$cjk$latin" ]; then
    printf '{"ok":true,"strategy":"none","level":"%s","targets":[],"skipped":[]}\n' "$level"
    exit 0
fi

# 校验字体存在
for v in cur cjk latin; do
    eval "n=\$$v"
    [ -n "$n" ] && [ ! -f "$FONTS/$n" ] && { eval "$v=''"; }
done

if [ -z "$cur$cjk$latin" ]; then
    printf '{"ok":false,"error":"配置的字体文件都不存在","targets":[]}\n'
    exit 1
fi

case "$rom_type" in
    HyperOS|MIUI) strategy="theme-copy" ;;
    *)            strategy="module-mount" ;;
esac

# ---- theme-copy：单目标（SystemUI 只认 theme_webview/Roboto-Regular.ttf）----
if [ "$strategy" = "theme-copy" ]; then
    # 优先全局，其次中英文任意一个
    src="$cur"
    [ -n "$src" ] || src="$cjk"
    [ -n "$src" ] || src="$latin"
    printf '{"ok":true,"strategy":"theme-copy","level":"%s","src":"%s","targets":[{"slot":"Roboto-Regular.ttf","src":"%s","dst":"/data/system/theme/fonts/Roboto-Regular.ttf","partition":"system"}],"skipped":[]}\n' \
        "$level" "$src" "$src"
    exit 0
fi

# ---- module-mount：按槽位分类生成软链计划 ----
# 槽位来源：classifier 的分类结果
CLASS=$(sh "$MODDIR/engine/classifier.sh" 2>/dev/null)

printf '{"ok":true,"strategy":"module-mount","level":"%s","targets":[' "$level"
FIRST=1
# 从 classifier 输出里逐个取 name/role/risk/partition
printf '%s' "$CLASS" | sed 's/},{/}\n{/g' | while IFS= read -r item; do
    case "$item" in *'"name"'*) ;; *) continue ;; esac
    name=$(printf '%s' "$item" | sed -n 's/.*"name":"\([^"]*\)".*/\1/p')
    role=$(printf '%s' "$item" | sed -n 's/.*"role":"\([^"]*\)".*/\1/p')
    risk=$(printf '%s' "$item" | sed -n 's/.*"risk":"\([^"]*\)".*/\1/p')
    part=$(printf '%s' "$item" | sed -n 's/.*"partition":"\([^"]*\)".*/\1/p')
    [ -n "$name" ] || continue
    [ "$risk" = "protected" ] && continue

    # 选择源字体
    src=""
    case "$role" in
        core-main)  src="$cur"; [ -n "$src" ] || src="$cjk"; [ -n "$src" ] || src="$latin" ;;
        core-cjk)   src="$cjk"; [ -n "$src" ] || src="$cur" ;;
        core-latin) src="$latin"; [ -n "$src" ] || src="$cur" ;;
        *)          src="$cur" ;;
    esac
    # level 过滤：core 只换核心，all 换所有 safe
    [ "$level" = "core" ] && case "$role" in core-main|core-cjk|core-latin) ;; *) continue ;; esac
    [ -n "$src" ] || continue
    [ -f "$FONTS/$src" ] || continue
    # TTC 槽位与 TTF 源的兼容性：
    # minikin 用 FreeType 按文件内容识别格式，不看扩展名，TTF 放入 .ttc 槽位可加载。
    # 但 TTC 内的 <font index=N> 对 TTF 无意义，会退化为 index 0。
    # 因此放行，由 status/mount 层标记为 medium 风险。

    echo "$name	$src	$part"
done > "$MODDIR/config/.plan.tmp" 2>/dev/null

# 输出
FIRST=1
while IFS='	' read -r name src part; do
    [ -n "$name" ] || continue
    [ $FIRST -eq 1 ] || printf ','
    printf '{"slot":"%s","src":"%s","partition":"%s","dst":"%s"}' \
        "$(printf '%s' "$name" | sed 's/"/\\"/g')" \
        "$(printf '%s' "$src" | sed 's/"/\\"/g')" \
        "$(printf '%s' "$part" | sed 's/"/\\"/g')" \
        "/system/fonts/$name"
    FIRST=0
done < "$MODDIR/config/.plan.tmp"
printf '],"skipped":[]}\n'
rm -f "$MODDIR/config/.plan.tmp"
exit 0
