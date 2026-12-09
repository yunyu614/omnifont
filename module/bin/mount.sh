#!/system/bin/sh
# OmniFont - 应用字体（复制方式，与 post-fs-data.sh 完全一致）
#
# 用法：sh mount.sh <字体文件名>
# 输出：单行 JSON

MODDIR=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
[ -n "$MODDIR" ] || MODDIR=$(pwd)
. "$MODDIR/bin/paths.sh" 2>/dev/null

FONT_NAME="$1"
# 无参数时读配置（omni.sh 的 apply 不传参）
if [ -z "$FONT_NAME" ] && [ -f "$CONFDIR/current" ]; then
    FONT_NAME=$(cat "$CONFDIR/current" 2>/dev/null | tr -d '\r\n ')
fi
[ -n "$FONT_NAME" ] || { echo '{"ok":false,"detail":"缺少字体名"}'; exit 1; }

FONT="$FONTS/$FONT_NAME"
[ -f "$FONT" ] || { echo '{"ok":false,"detail":"字体不存在"}'; exit 1; }

case "$(od -An -tx1 -N4 "$FONT" 2>/dev/null | tr -d ' \n')" in
    00010000|4f54544f|74746366|74727565) ;;
    *) echo '{"ok":false,"detail":"不是有效的字体文件"}'; exit 1 ;;
esac

mkdir -p "$THEME_FONTS" "$CONFDIR" 2>/dev/null

# 记录 theme_webview 原始指向（首次，用于恢复）
if [ ! -f "$WEBVIEW_ORIG" ] && [ -L "$WEBVIEW_TARGET" ]; then
    readlink "$WEBVIEW_TARGET" > "$WEBVIEW_ORIG" 2>/dev/null
fi

# 复制到主题字体目录（cp 创建的文件继承 theme_data_file，SystemUI 可读）
if ! cp -f "$FONT" "$THEME_FONTS/Roboto-Regular.ttf.tmp" 2>/dev/null || \
   ! mv -f "$THEME_FONTS/Roboto-Regular.ttf.tmp" "$THEME_FONTS/Roboto-Regular.ttf" 2>/dev/null; then
    echo '{"ok":false,"detail":"复制到主题目录失败"}'
    exit 1
fi

HASH=$(md5sum "$FONT" 2>/dev/null | cut -d' ' -f1)
[ -n "$HASH" ] && echo "$HASH" > "$MD5FILE" 2>/dev/null

# 目标不存在就不动链（避免把系统指到空文件）
[ -f "$THEME_FONTS/Roboto-Regular.ttf" ] || { echo '{"ok":false,"detail":"字体文件未就位"}'; exit 1; }

# 把 theme_webview 的软链指过去
rm -f "$WEBVIEW_TARGET" 2>/dev/null
ln -sf "$THEME_FONTS/Roboto-Regular.ttf" "$WEBVIEW_TARGET" 2>/dev/null

echo "$FONT_NAME" > "$CUR" 2>/dev/null
echo "$FONT_NAME" > "$APPLIED" 2>/dev/null

echo '{"ok":true,"applied":"'"$FONT_NAME"'","path":"'"$THEME_FONTS/Roboto-Regular.ttf"'"}'
