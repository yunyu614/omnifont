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

BACKUP="$MODDIR/backup/theme-orig"
THEME_DIR=/data/system/theme/fonts
TARGET="$THEME_DIR/Roboto-Regular.ttf"
WEBVIEW=/data/system/fonts/theme_webview/Roboto-Regular.ttf

_backup_once() {
    # 只在第一次修改前备份；备份失败则拒绝修改（fail-closed）
    [ -f "$BACKUP/meta.txt" ] && return 0
    mkdir -p "$BACKUP" 2>/dev/null || return 1

    # 原始主题字体文件
    if [ -f "$TARGET" ]; then
        cp -f "$TARGET" "$BACKUP/Roboto-Regular.ttf" 2>/dev/null || return 1
    fi

    # 原始 webview 指向
    if [ -L "$WEBVIEW" ]; then
        readlink "$WEBVIEW" > "$BACKUP/webview-link.txt" 2>/dev/null
    elif [ -f "$WEBVIEW" ]; then
        cp -f "$WEBVIEW" "$BACKUP/webview-file.bak" 2>/dev/null
    fi

    # 权限与 SELinux 上下文
    {
        echo "target_exists=$( [ -f "$TARGET" ] && echo 1 || echo 0 )"
        [ -f "$TARGET" ] && echo "target_perm=$(stat -c '%a %U:%G' "$TARGET" 2>/dev/null)"
        [ -f "$TARGET" ] && echo "target_context=$(ls -Z "$TARGET" 2>/dev/null | awk '{print $1}')"
        echo "webview_type=$( [ -L "$WEBVIEW" ] && echo link || { [ -f "$WEBVIEW" ] && echo file || echo none; } )"
        echo "created_by=omnifont"
        echo "time=$(date '+%Y-%m-%d %H:%M:%S')"
    } > "$BACKUP/meta.txt" 2>/dev/null

    return 0
}

_apply() {
    src="$1"
    [ -n "$src" ] || { echo '{"ok":false,"backend":"theme_copy","error":"缺少源字体"}'; return 1; }
    [ -f "$FONTS/$src" ] || { echo '{"ok":false,"backend":"theme_copy","error":"源字体不存在"}'; return 1; }

    mkdir -p "$THEME_DIR" "$CONFDIR" 2>/dev/null

    # 【fail-closed】改任何东西之前先备份原始主题字体
    _backup_once || { echo '{"ok":false,"backend":"theme_copy","error":"备份原始主题字体失败，拒绝修改"}'; return 1; }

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
    # 1. 恢复原始主题字体文件（有备份才恢复；没备份说明本来就没有，删掉我们创建的）
    if [ -f "$BACKUP/Roboto-Regular.ttf" ]; then
        cp -f "$BACKUP/Roboto-Regular.ttf" "$TARGET" 2>/dev/null
    else
        rm -f "$TARGET" 2>/dev/null
    fi
    rm -f "$TARGET.tmp" 2>/dev/null

    # 2. 恢复 webview：优先用备份的原始指向
    orig=""
    [ -f "$BACKUP/webview-link.txt" ] && orig=$(cat "$BACKUP/webview-link.txt" 2>/dev/null)
    if [ -z "$orig" ] && [ -f "$BACKUP/webview-file.bak" ]; then
        rm -f "$WEBVIEW" 2>/dev/null
        cp -f "$BACKUP/webview-file.bak" "$WEBVIEW" 2>/dev/null
        printf '{"ok":true,"backend":"theme_copy","restored":"file"}\n'
        return 0
    fi
    # 没有备份就不猜原始路径，只删掉我们创建的软链
    if [ -n "$orig" ]; then
        rm -f "$WEBVIEW" 2>/dev/null
        ln -sf "$orig" "$WEBVIEW" 2>/dev/null
        printf '{"ok":true,"backend":"theme_copy","restored":"%s"}\n' "$orig"
    else
        printf '{"ok":true,"backend":"theme_copy","restored":"none","note":"无原始备份，仅移除本模块创建的链接"}\n'
    fi
}

case "$1" in
    apply)    _apply "$2" ;;
    verify)   _verify ;;
    rollback) _rollback ;;
    *)        echo "用法: theme_copy.sh apply <font>|verify|rollback" ;;
esac
