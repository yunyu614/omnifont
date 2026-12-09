#!/system/bin/sh
# OmniFont Mount Backend - B 模式：独立挂载
#
# 【定位】没有可用 magic mount 时的最后手段。
#
# 【两种目标，必须区分】
#   theme         /data/system/theme/fonts/      HyperOS/MIUI 主题字体链
#                 源与目标同在 theme_data_file 域，bind 后权限可读
#   system_fonts  /system/fonts/                 AOSP 通用系统字体
#                 bind 源在 adb_data_file 域，SystemUI 读会被 SELinux 拒
#                 —— 因此 Enforcing 下直接判定不可用
#
# 【安全原则】
#   1. SELinux 状态未知 → 视为不可用（fail-closed），不默认放行
#   2. 只 umount 本模块自己创建的挂载（记录在 config/mount-owners）
#   3. 不做 remount 系统分区读写
#   4. 不改 SELinux 策略
#
# 接口：detect / apply / verify / rollback / owners

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/../.." 2>/dev/null && pwd)}
FONTS="$MODDIR/fonts"
CONFDIR="$MODDIR/config"
OWNERS="$CONFDIR/mount-owners"

THEME_DIR=/data/system/theme/fonts
THEME_TARGET="$THEME_DIR/Roboto-Regular.ttf"
SYS_DIR=/system/fonts

# ---- 目标类型判定 ----
_target_kind() {
    if [ -d "$THEME_DIR" ]; then
        echo "theme"
    elif [ -d "$SYS_DIR" ]; then
        echo "system_fonts"
    else
        echo "none"
    fi
}

_target_path() {
    case "$(_target_kind)" in
        theme)        echo "$THEME_TARGET" ;;
        system_fonts) echo "$SYS_DIR/OmniFont_Probe.ttf" ;;
        *)            echo "" ;;
    esac
}

_se() { getenforce 2>/dev/null | tr 'A-Z' 'a-z'; }

# ---- 挂载所有者记录 ----
_owner_add() {
    mkdir -p "$CONFDIR" 2>/dev/null
    touch "$OWNERS" 2>/dev/null
    grep -qxF "$1" "$OWNERS" 2>/dev/null || printf '%s\n' "$1" >> "$OWNERS" 2>/dev/null
}
_owner_has() {
    [ -f "$OWNERS" ] && grep -qxF "$1" "$OWNERS" 2>/dev/null
}
_owner_del() {
    [ -f "$OWNERS" ] || return 0
    grep -vxF "$1" "$OWNERS" > "$OWNERS.tmp" 2>/dev/null && mv -f "$OWNERS.tmp" "$OWNERS" 2>/dev/null
}

# ---- 能力探测 ----
_detect() {
    reasons=""
    kind=$(_target_kind)
    [ "$kind" != "none" ] || reasons="$reasons no-font-dir;"

    [ "$(id -u 2>/dev/null)" = "0" ] || reasons="$reasons not-root;"
    command -v mount >/dev/null 2>&1  || reasons="$reasons no-mount;"
    command -v umount >/dev/null 2>&1 || reasons="$reasons no-umount;"

    se=$(_se)
    case "$se" in
        enforcing)
            # 通用系统字体：bind 会让 SystemUI 遇到 adb_data_file，直接判定不可用
            [ "$kind" = "system_fonts" ] && reasons="$reasons selinux-enforcing-blocks-system-fonts;"
            ;;
        permissive) ;;
        "")         reasons="$reasons selinux-unknown;" ;;   # fail-closed
        *)          reasons="$reasons selinux-unknown;" ;;
    esac

    # 用户必须显式开启
    [ -f "$CONFDIR/standalone-enabled" ] || reasons="$reasons not-enabled;"

    # 目标父目录可写
    tp=$(_target_path)
    if [ -n "$tp" ]; then
        d=$(dirname "$tp" 2>/dev/null)
        [ -d "$d" ] && [ -w "$d" ] || reasons="$reasons target-not-writable;"
    fi

    if [ -z "$reasons" ]; then
        printf '{"ok":true,"backend":"standalone_bind","available":true,"targetKind":"%s","selinux":"%s"}\n' "$kind" "$se"
    else
        printf '{"ok":true,"backend":"standalone_bind","available":false,"targetKind":"%s","selinux":"%s","reasons":"%s"}\n' \
            "${kind:-none}" "${se:-unknown}" \
            "$(printf '%s' "$reasons" | sed 's/;/; /g; s/^ //; s/; $//')"
    fi
}

# ---- 应用 ----
_apply() {
    r=$(_detect)
    case "$r" in
        *'"available":true'*) ;;
        *) printf '%s\n' "$r"; return 1 ;;
    esac

    src="$1"
    [ -f "$FONTS/$src" ] || { echo '{"ok":false,"backend":"standalone_bind","error":"源字体不存在"}'; return 1; }

    tp=$(_target_path)
    [ -n "$tp" ] || { echo '{"ok":false,"backend":"standalone_bind","error":"无可用目标"}'; return 1; }

    # 已存在的挂载：只有属于我们才撤
    if grep -q " $tp " /proc/mounts 2>/dev/null; then
        _owner_has "$tp" || {
            printf '{"ok":false,"backend":"standalone_bind","error":"目标已被其他挂载占用且不属于本模块"}\n'
            return 1
        }
        umount "$tp" 2>/dev/null
    fi

    # 目标必须是普通文件
    [ -f "$tp" ] || touch "$tp" 2>/dev/null || {
        echo '{"ok":false,"backend":"standalone_bind","error":"目标不可创建"}'; return 1
    }

    if mount --bind "$FONTS/$src" "$tp" 2>/dev/null; then
        _owner_add "$tp"
        printf '{"ok":true,"backend":"standalone_bind","applied":"%s","target":"%s"}\n' "$src" "$tp"
    else
        echo '{"ok":false,"backend":"standalone_bind","error":"bind 失败"}'
        return 1
    fi
}

# ---- 验证 ----
_verify() {
    tp=$(_target_path)
    [ -n "$tp" ] || { echo '{"ok":false,"backend":"standalone_bind","error":"无目标"}'; return 1; }

    if ! grep -q " $tp " /proc/mounts 2>/dev/null; then
        echo '{"ok":false,"backend":"standalone_bind","mounted":false}'
        return 0
    fi
    _owner_has "$tp" || {
        echo '{"ok":false,"backend":"standalone_bind","mounted":true,"owner":"other"}'
        return 0
    }
    # 内容一致性
    s1=$(stat -Lc %s "$tp" 2>/dev/null || echo -1)
    [ "$s1" != "-1" ] && [ "$s1" -gt 0 ] 2>/dev/null && \
        printf '{"ok":true,"backend":"standalone_bind","mounted":true,"size":%s,"owner":"omnifont"}\n' "$s1" || \
        echo '{"ok":false,"backend":"standalone_bind","mounted":true,"size":0}'
}

# ---- 回滚（只撤自己的）----
_rollback() {
    tp=$(_target_path)
    n=0
    if [ -n "$tp" ] && grep -q " $tp " /proc/mounts 2>/dev/null && _owner_has "$tp"; then
        umount "$tp" 2>/dev/null && { _owner_del "$tp"; n=$((n + 1)); }
    fi
    # 兜底：清理 owners 里记录的所有挂载
    if [ -f "$OWNERS" ]; then
        while IFS= read -r p; do
            [ -n "$p" ] || continue
            grep -q " $p " /proc/mounts 2>/dev/null && umount "$p" 2>/dev/null
            _owner_del "$p"
            n=$((n + 1))
        done < "$OWNERS"
    fi
    printf '{"ok":true,"backend":"standalone_bind","unmounted":%d}\n' "$n"
}

# ---- 模式拆分 ----
# probe  只检测能力，不碰任何字体槽位
# global 批量替换系统字体槽位（当前架构下不提供，明确说明原因）

_probe() {
    r=$(_detect)
    printf '%s\n' "$r" | sed 's/"ok":true,"backend":"standalone_bind"/"ok":true,"backend":"standalone_probe"/'
}

_global() {
    # 全局替换需要同时满足：
    #   1. 目标槽位在 /system/fonts 等系统分区，bind 源在 adb_data_file 域
    #   2. SystemUI/system_server 必须以自身域读到源文件
    #   3. 当前架构没有能力在 bind 后修正目标文件的 SELinux 标签
    # 因此这里明确返回"暂不支持"，而不是用一个探测文件伪装成全局替换。
    se=$(_se)
    printf '{"ok":false,"backend":"standalone_global","supported":false,"selinux":"%s","reason":"bind 源位于 adb_data_file 域，当前架构无法保证目标文件 SELinux 标签与 SystemUI 可读性；为避免 SystemUI 卡死与开机循环，独立全局挂载暂不支持，请使用 magic_mount 或 theme_copy 后端"}\n' "${se:-unknown}"
}

case "$1" in
    probe)    _probe ;;
    global)   _global ;;
    detect)   _detect ;;
    apply)    _apply "$2" ;;
    verify)   _verify ;;
    rollback) _rollback ;;
    owners)
        [ -f "$OWNERS" ] && cat "$OWNERS" || echo "(无记录)"
        ;;
    target)   _target_path ;;
    *)        echo "用法: standalone_bind.sh probe|global|detect|apply <font>|verify|rollback|owners|target" ;;
esac
