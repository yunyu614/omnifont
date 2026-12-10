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

TSV_OUT=0
case "$1" in tsv) TSV_OUT=1 ;; esac
mkdir -p "$CONFDIR" 2>/dev/null
PLAN_TMP="$CONFDIR/.plan.tmp.$$"
TAB=$(printf '\t')
trap 'rm -f "$PLAN_TMP"' 0 HUP INT TERM

rom_type=$(sh "$MODDIR/engine/detector.sh" rom 2>/dev/null)
level=""
[ -f "$CONFDIR/level" ] && level=$(cat "$CONFDIR/level" 2>/dev/null | tr -d '\r\n')
[ -n "$level" ] || level="core"
case "$level" in safe|core|all) ;; *) level="core" ;; esac

cur=""; cjk=""; latin=""
[ -f "$CONFDIR/current" ] && cur=$(cat "$CONFDIR/current" 2>/dev/null | tr -d '\r\n')
[ -f "$CONFDIR/cjk" ] && cjk=$(cat "$CONFDIR/cjk" 2>/dev/null | tr -d '\r\n')
[ -f "$CONFDIR/latin" ] && latin=$(cat "$CONFDIR/latin" 2>/dev/null | tr -d '\r\n')

# 无任何配置 → 空计划
if [ -z "$cur$cjk$latin" ]; then
    [ "$TSV_OUT" = "1" ] || printf '{"ok":true,"strategy":"none","level":"%s","targets":[],"skipped":[]}\n' "$level"
    exit 0
fi

# 校验字体存在
for v in cur cjk latin; do
    eval "n=\$$v"
    [ -n "$n" ] && [ ! -f "$FONTS/$n" ] && { eval "$v=''"; }
done

if [ -z "$cur$cjk$latin" ]; then
    [ "$TSV_OUT" = "1" ] || printf '{"ok":false,"error":"配置的字体文件都不存在","targets":[]}\n'
    exit 1
fi

case "$rom_type" in
    HyperOS|MIUI) strategy="theme-copy" ;;
    *)
        [ "$TSV_OUT" = "1" ] || printf '{"ok":false,"error":"OmniFont Xiaomi Edition 仅支持已识别的 MIUI / HyperOS；当前环境拒绝生成可写计划","strategy":"unsupported","targets":[]}\\n'
        exit 2
        ;;
esac

# ---- theme-copy：单目标（SystemUI 只认 theme_webview/Roboto-Regular.ttf）----
if [ "$strategy" = "theme-copy" ]; then
    # 优先全局，其次中英文任意一个
    src="$cur"
    [ -n "$src" ] || src="$cjk"
    [ -n "$src" ] || src="$latin"
    if [ "$TSV_OUT" = "1" ]; then
        printf 'Roboto-Regular.ttf\t%s\ttheme\n' "$src"
    else
        printf '{"ok":true,"strategy":"theme-copy","level":"%s","src":"%s","targets":[{"slot":"Roboto-Regular.ttf","src":"%s","dst":"/data/system/theme/fonts/Roboto-Regular.ttf","partition":"system"}],"skipped":[]}\n' \
            "$level" "$src" "$src"
    fi
    exit 0
fi

# ---- module-mount：按槽位分类生成软链计划 ----
# 槽位来源：classifier 的分类结果
CLASS=$(sh "$MODDIR/engine/classifier.sh" tsv 2>/dev/null)

[ "$TSV_OUT" = "1" ] || printf '{"ok":true,"strategy":"module-mount","level":"%s","targets":[' "$level"
FIRST=1
# 从 classifier 输出里逐个取 name/role/risk/partition
printf '%s\n' "$CLASS" | while IFS="$TAB" read -r name part size role risk fam lang; do
    [ -n "$name" ] || continue
    [ "$risk" = "protected" ] && continue
    case "$part" in system|system_ext|product|vendor|odm) ;; *) continue ;; esac
    case "$level" in
        safe) [ "$role" = "core-main" ] || continue ;;
        core) case "$role" in core-main|core-cjk|core-latin) ;; *) continue ;; esac ;;
        all) [ "$risk" = "safe" ] || continue ;;
    esac

    # 选择源字体
    #
    # 【关键】槽位语言必须和字体语言匹配。
    # fonts.xml 里 sans-serif 家族第一位的槽位（Roboto-Regular.ttf 等）是西文入口，
    # 中文字体自带西文字形，占用它会把西文设计整体换成中文字体的西文
    # （FontMM issue #6 记录过这个坑）。
    #
    # 判定依赖 engine/lang.sh：latin / cjk / both / min / unknown
    #   both 两种槽位都能用；latin 只能进西文槽；cjk 只能进中文槽；
    #   min/unknown 只在没有更合适字体时兜底。
    src=""
    case "$role" in
        core-main)
            # 系统主入口：必须西文优先，纯中文字体不能顶
            src="$latin"; [ -n "$src" ] || src="$cur"
            if [ -n "$src" ]; then
                fl=$(sh "$MODDIR/engine/lang.sh" "$FONTS/$src" 2>/dev/null)
                case "$fl" in
                    latin|both) ;;
                    *) src="" ;;
                esac
            fi
            ;;
        core-cjk)
            src="$cjk"; [ -n "$src" ] || src="$cur"
            if [ -n "$src" ]; then
                fl=$(sh "$MODDIR/engine/lang.sh" "$FONTS/$src" 2>/dev/null)
                case "$fl" in
                    cjk|both) ;;
                    *) src="" ;;
                esac
            fi
            ;;
        core-latin)
            src="$latin"; [ -n "$src" ] || src="$cur"
            if [ -n "$src" ]; then
                fl=$(sh "$MODDIR/engine/lang.sh" "$FONTS/$src" 2>/dev/null)
                case "$fl" in
                    latin|both) ;;
                    *) src="" ;;
                esac
            fi
            ;;
        *)
            src="$cur"
            ;;
    esac
    [ -n "$src" ] || continue
    [ -f "$FONTS/$src" ] || continue
    # TTC 槽位与 TTF 源的兼容性：
    # minikin 用 FreeType 按文件内容识别格式，不看扩展名，TTF 放入 .ttc 槽位可加载。
    # 但 TTC 内的 <font index=N> 对 TTF 无意义，会退化为 index 0。
    # 因此放行，由 status/mount 层标记为 medium 风险。

    echo "$name	$src	$part"
done > "$PLAN_TMP" 2>/dev/null

# 输出
if [ "$TSV_OUT" = "1" ]; then
    while IFS="$TAB" read -r name src part; do
        [ -n "$name" ] || continue
        printf '%s\t%s\t%s\n' "$name" "$src" "$part"
    done < "$PLAN_TMP"
    rm -f "$PLAN_TMP"
    exit 0
fi

FIRST=1
while IFS="$TAB" read -r name src part; do
    [ -n "$name" ] || continue
    [ $FIRST -eq 1 ] || printf ','
    # 管理器原生 overlay 必须位于 module/system/ 下。
    case "$part" in
        system) dst="$MODDIR/system/fonts/$name" ;;
        system_ext|product|vendor|odm) dst="$MODDIR/system/$part/fonts/$name" ;;
        *) continue ;;
    esac
    printf '{"slot":"%s","src":"%s","partition":"%s","dst":"%s"}' \
        "$(printf '%s' "$name" | sed 's/\\/\\\\/g; s/"/\\"/g')" \
        "$(printf '%s' "$src" | sed 's/\\/\\\\/g; s/"/\\"/g')" \
        "$(printf '%s' "$part" | sed 's/\\/\\\\/g; s/"/\\"/g')" \
        "$(printf '%s' "$dst" | sed 's/\\/\\\\/g; s/"/\\"/g')"
    FIRST=0
done < "$PLAN_TMP"
printf '],"skipped":[]}\n'
rm -f "$PLAN_TMP"
exit 0
