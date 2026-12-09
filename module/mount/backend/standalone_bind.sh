#!/system/bin/sh
# OmniFont Mount Backend - B 模式：独立挂载（实验性）
#
# 【定位】这是"没有可用 magic mount 时的最后手段"。
#
# 【风险】bind mount 的 SELinux 上下文由源 inode 决定。字体源在
# /data/adb/modules（adb_data_file 域），SystemUI 读取会被拒绝，
# 历史上直接导致过 SystemUI 卡开机。
#
# 【策略】默认只做能力探测，不实际挂载。只有当：
#   1. 显式开启（config/standalone-enabled 存在）
#   2. 全部前置检查通过
#   3. 目标不是 /system（避免 context 断裂）
# 才允许在 theme 目录内做 bind。
#
# 接口：detect / apply / verify / rollback

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/../.." 2>/dev/null && pwd)}
FONTS="$MODDIR/fonts"
CONFDIR="$MODDIR/config"
THEME_DIR=/data/system/theme/fonts
TARGET="$THEME_DIR/Roboto-Regular.ttf"

_detect() {
    reasons=""

    [ "$(id -u 2>/dev/null)" = "0" ] || reasons="$reasons not-root;"
    command -v mount >/dev/null 2>&1 || reasons="$reasons no-mount;"
    command -v umount >/dev/null 2>&1 || reasons="$reasons no-umount;"
    [ -d "$THEME_DIR" ] || reasons="$reasons no-theme-dir;"

    # SELinux 状态
    se=$(getenforce 2>/dev/null || echo unknown)
    [ "$se" = "Enforcing" ] && reasons="$reasons selinux-enforcing;"

    # 用户是否显式开启
    [ -f "$CONFDIR/standalone-enabled" ] || reasons="$reasons not-enabled;"

    if [ -z "$reasons" ]; then
        echo '{"ok":true,"backend":"standalone_bind","available":true}'
    else
        printf '{"ok":false,"backend":"standalone_bind","available":false,"reasons":"%s"}\n' \
            "$(printf '%s' "$reasons" | sed 's/;/; /g; s/^ //; s/; $//')"
    fi
}

_apply() {
    r=$(_detect)
    case "$r" in
        *'"available":true'*) ;;
        *) echo "$r"; return 1 ;;
    esac

    src="$1"
    [ -f "$FONTS/$src" ] || { echo '{"ok":false,"backend":"standalone_bind","error":"源字体不存在"}'; return 1; }

    # 只允许在 theme 目录内 bind（目标是真实的空文件）
    [ -f "$TARGET" ] || touch "$TARGET" 2>/dev/null || {
        echo '{"ok":false,"backend":"standalone_bind","error":"目标不可创建"}'; return 1
    }

    umount "$TARGET" 2>/dev/null
    if mount --bind "$FONTS/$src" "$TARGET" 2>/dev/null; then
        printf '{"ok":true,"backend":"standalone_bind","applied":"%s"}\n' "$src"
    else
        echo '{"ok":false,"backend":"standalone_bind","error":"bind 失败"}'
        return 1
    fi
}

_verify() {
    grep -q " $TARGET " /proc/mounts 2>/dev/null && \
        printf '{"ok":true,"backend":"standalone_bind","mounted":true}\n' || \
        echo '{"ok":false,"backend":"standalone_bind","mounted":false}'
}

_rollback() {
    umount "$TARGET" 2>/dev/null
    echo '{"ok":true,"backend":"standalone_bind","unmounted":true}'
}

case "$1" in
    detect)   _detect ;;
    apply)    _apply "$2" ;;
    verify)   _verify ;;
    rollback) _rollback ;;
    *)        echo "用法: standalone_bind.sh detect|apply <font>|verify|rollback" ;;
esac
