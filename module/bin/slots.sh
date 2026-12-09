#!/system/bin/sh
# OmniFont - 槽位扫描
# 输出本机可安全替换的字体槽位（JSON）
# 用法: sh bin/slots.sh [字体文件扩展名]
#
# 分级策略：
#   core  默认替换，覆盖中英文主路径
#   extra 可选替换，衬线体与等宽体
#   skip  emoji / 符号 / 各语言 VF / 装饰字体，永不替换

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
SRC_EXT="${1:-.ttf}"

esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

# 判断槽位是否安全可换
judge() {
    n="$1"
    case "$n" in
        # 永不可换：emoji / 符号 / 图标
        *Emoji*|*emoji*|*Symbol*|*symbol*|*Icon*|*icon*) echo skip; return ;;
        # 永不可换：各语言专属 VF（换成中文体会让阿语/泰语变方块）
        MiSans*Arabic*|MiSans*Bengali*|MiSans*Devanagari*|MiSans*Gujarati*|MiSans*Gurmukhi*|\
        MiSans*Japanese*|MiSans*Kannada*|MiSans*Khmer*|MiSans*Korean*|MiSans*Lao*|\
        MiSans*Malayalam*|MiSans*Myanmar*|MiSans*Odia*|MiSans*Tamil*|MiSans*Telugu*|\
        MiSans*Thai*|MiSans*Tibetan*|MiSansTCVF*|MiSansL3*) echo skip; return ;;
        # 永不可换：装饰 / 艺术字体（系统字体样式选择器依赖）
        Bebas*|Coca*|FZFW*|Chamberi*|DelaGothic*|Gulfs*|Carrois*|ComingSoon*|\
        Cutive*|Dancing*|Beihaibei*|C800*) echo skip; return ;;
        # 核心
        MiSansVF_Overlay.ttf|Roboto-Regular.ttf) echo core; return ;;
        # 可选
        NotoSerifCJK-Regular.ttc|DroidSansMono.ttf) echo extra; return ;;
    esac
    echo other
}

printf '{"ok":true,"slots":['

FIRST=1
for f in /system/fonts/*.ttf /system/fonts/*.ttc /system/fonts/*.otf; do
    [ -e "$f" ] || continue
    base=$(basename "$f")
    # 扩展名不匹配则跳过（TTF 字体不能挂到 TTC 槽位）
    case "$base" in
        *"$SRC_EXT") ;;
        *) continue ;;
    esac
    lv=$(judge "$base")
    [ "$lv" = "skip" ] && continue
    [ "$lv" = "other" ] && continue

    link=0
    [ -L "$f" ] && link=1

    [ $FIRST -eq 1 ] || printf ','
    printf '{"name":"%s","level":"%s","symlink":%s}' "$(esc "$base")" "$lv" "$link"
    FIRST=0
done

printf ']}\n'
exit 0
