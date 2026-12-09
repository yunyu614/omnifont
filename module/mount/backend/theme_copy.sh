#!/system/bin/sh
# OmniFont Mount Backend - HyperOS/MIUI 主题字体链
#
# 原理：
#   SystemUI 读 /data/system/fonts/theme_webview/Roboto-Regular.ttf
#   → 我们把它指向 /data/system/theme/fonts/Roboto-Regular.ttf
#   → 再把用户字体复制到该路径
#
# 为什么复制而不是 bind：
#   bind 的源在 /data/adb/modules（adb_data_file 域），SystemUI 读会被 SELinux 拒。
#   复制进 theme_data_file 目录后权限域天然正确。
#
# 接口：apply / verify / rollback

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/../.." 2>/dev/null && pwd)}
FONTS="$MODDIR/fonts"
CONFDIR="$MODDIR/config"

THEME_DIR=/data/system/theme/fonts
TARGET="$THEME_DIR/Roboto-Regular.ttf"
WEBVIEW=/data/system/fonts/theme_webview/Roboto-Regular.ttf
ORIG=/system/fonts/MiSansVF.ttf

_apply() {
    src="$1"
    [ -n "$src" ] || { echo '{"ok":false,"backend":"theme_copy","error":"缺少源字体"}'; return 1; }
    [ -f "$FONTS/$src" ] || { echo '{"ok":false,"backend":"theme_copy","error":"源字体不存在"}'; return 1; }

    mkdir -p "$THEME_DIR" "$CONFDIR" 2>/dev/null

    # 记录原始指向（首次）
    if [ ! -f "$CONFDIR/webview-orig" ] && [ -L "$WEBVIEW" ]; then
        readlink "$WEBVIEW" > "$CONFDIR/webview-orig" 2>/dev/null
    fi

    # 复制（临时 → 校验 → rename）
    if ! cp -f "$FONTS/$src" "$TARGET.tmp" 2>/dev/null; then
        echo '{"ok":false,"backend":"theme_copy","error":"复制失败"}'; return 1
    fi
    S1=$(stat -c %s "$FONTS/$src" 2>/dev/null || echo -1)
    S2=$(stat -c %s "$TARGET.tmp" 2>/dev/null || echo -2)
    if [ "$S1" != "$S2" ]; then
        rm -f "$TARGET.tmp" 2>/dev/null
        echo '{"ok":false,"backend":"theme_copy","error":"校验失败"}'; return 1
    fi
    mv -f "$TARGET.tmp" "$TARGET" 2>/dev/null || { echo '{"ok":false,"backend":"theme_copy","error":"替换失败"}'; return 1; }

    # 修链
    [ -L "$WEBVIEW" ] && rm -f "$WEBVIEW" 2>/dev/null
    ln -sf "$TARGET" "$WEBVIEW" 2>/dev/null

    printf '{"ok":true,"backend":"theme_copy","applied":"%s","target":"%s"}\n' "$src" "$TARGET"
}

_verify() {
    ok=1
    [ -s "$TARGET" ] || ok=0
    [ -L "$WEBVIEW" ] || ok=0
    if [ "$ok" = "1" ]; then
        cur=$(readlink "$WEBVIEW" 2>/dev/null)
        [ "$cur" = "$TARGET" ] || ok=0
    fi
    if [ "$ok" = "1" ]; then
        printf '{"ok":true,"backend":"theme_copy","size":%s}\n' "$(stat -c %s "$TARGET" 2>/dev/null || echo 0)"
    else
        echo '{"ok":false,"backend":"theme_copy"}'
    fi
}

_rollback() {
    rm -f "$TARGET" "$TARGET.tmp" 2>/dev/null
    orig=""
    [ -f "$CONFDIR/webview-orig" ] && orig=$(cat "$CONFDIR/webview-orig" 2>/dev/null)
    [ -n "$orig" ] || orig="$ORIG"
    rm -f "$WEBVIEW" 2>/dev/null
    ln -sf "$orig" "$WEBVIEW" 2>/dev/null
    printf '{"ok":true,"backend":"theme_copy","restored":"%s"}\n' "$orig"
}

case "$1" in
    apply)    _apply "$2" ;;
    verify)   _verify ;;
    rollback) _rollback ;;
    *)        echo "用法: theme_copy.sh apply <font>|verify|rollback" ;;
esac
