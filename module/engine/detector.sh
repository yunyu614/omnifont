#!/system/bin/sh
# OmniFont - 统一环境探测
#
# 用法：sh detector.sh manager|version|rom|metamodule|capability|json
#
# 设计：单一入口，所有调用方（boot-guard / mount-engine / WebUI）都从这里取，
# 不允许各自实现一套判断。

# 不依赖 paths.sh：探测阶段可能还没初始化

_manager() {
    # Magisk
    if [ -f /data/adb/magisk/magisk ] || [ -x /data/adb/magisk/busybox ] && [ -d /data/adb/magisk ]; then
        echo "Magisk"; return
    fi
    # APatch
    if [ -d /data/adb/ap ] || command -v apd >/dev/null 2>&1; then
        echo "APatch"; return
    fi
    # KernelSU 家族：看 ksud 的特征
    if [ -d /data/adb/ksu ] || command -v ksud >/dev/null 2>&1; then
        # SukiSU Ultra 会在 ksud 版本串里出现 sukisu，或存在独立标记
        if [ -f /data/adb/sukisu ] || [ -d /data/adb/sukisu ] || \
           (command -v ksud >/dev/null 2>&1 && ksud -V 2>/dev/null | grep -qi sukisu); then
            echo "SukiSU"; return
        fi
        # KernelSU Next
        if [ -d /data/adb/ksunext ] || [ -f /data/adb/ksunext ] || \
           (command -v ksud >/dev/null 2>&1 && ksud -V 2>/dev/null | grep -qi "next"); then
            echo "KernelSU-Next"; return
        fi
        echo "KernelSU"; return
    fi
    echo "Unknown"
}

_manager_version() {
    case "$(_manager)" in
        Magisk)        /data/adb/magisk/magisk -v 2>/dev/null || echo "" ;;
        KernelSU|KernelSU-Next|SukiSU|APatch)
            ksud -V 2>/dev/null || apd -V 2>/dev/null || echo "" ;;
        *) echo "" ;;
    esac
}

_rom_type() {
    os=$(getprop ro.mi.os.version.name 2>/dev/null)
    mi=$(getprop ro.miui.ui.version.name 2>/dev/null)
    sam=$(getprop ro.build.version.oneui 2>/dev/null)
    oplus=$(getprop ro.build.version.oplusrom 2>/dev/null)
    oxygen=$(getprop ro.oxygen.version 2>/dev/null)
    flyme=$(getprop ro.build.display.id 2>/dev/null)
    vivos=$(getprop ro.vivo.os.build.display.id 2>/dev/null)
    prop_brand=$(getprop ro.product.brand 2>/dev/null | tr 'A-Z' 'a-z')

    [ -n "$os" ] && { echo "HyperOS"; return; }
    [ -n "$mi" ] && { echo "MIUI"; return; }
    [ -n "$sam" ] && { echo "OneUI"; return; }
    [ -n "$oxygen" ] && { echo "OxygenOS"; return; }
    [ -n "$oplus" ] && { echo "ColorOS"; return; }
    case "$flyme" in *[Ff]lyme*) echo "Flyme"; return ;; esac
    case "$vivos" in *[Oo]riginOS*|*[Oo]rigin*) echo "OriginOS"; return ;; esac
    case "$prop_brand" in
        google) echo "Pixel"; return ;;
        *)
            if [ -f /system/etc/fonts.xml ] && [ ! -d /data/system/theme/fonts ]; then
                echo "AOSP"
            else
                echo "Generic"
            fi
            ;;
    esac
}

# 挂载能力：magic mount（模块 system/ 自动映射）/ overlayfs / bind
_capability() {
    cap=""
    # 模块 system/ 目录是否有 magic mount（管理器在 boot 时把 $MODDIR/system 映射到 /system）
    # 无法直接探测，按管理器推断
    case "$(_manager)" in
        Magisk|KernelSU|KernelSU-Next|SukiSU|APatch) cap="magic-mount" ;;
    esac
    # overlayfs 支持
    if grep -q overlay /proc/filesystems 2>/dev/null; then
        cap="$cap,overlayfs"
    fi
    # bind 能力（总是有）
    cap="$cap,bind"
    echo "$cap" | sed 's/^,//'
}

# 启动模式：normal / late-load
# KernelSU 的 late-load 是在系统起来后才加载模块，此时 sys.boot_completed 已是 1。
# 这个区别决定 boot-guard 是否该写 booting 标记（late-load 写标记会导致下次开机误回滚）。
_boot_mode() {
    if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; then
        echo "late-load"
    else
        echo "normal"
    fi
}

_metamodule() {
    for m in /data/adb/modules/*/module.prop; do
        [ -f "$m" ] || continue
        if grep -q '^metamodule=1' "$m" 2>/dev/null; then
            basename "$(dirname "$m")"
            return
        fi
    done
    echo ""
}

# 其他字体模块（冲突检测）
_conflicts() {
    out=""
    for m in /data/adb/modules/*/; do
        [ -d "$m" ] || continue
        id=$(basename "$m")
        [ "$id" = "omnifont" ] && continue
        [ -d "${m}system/fonts" ] && out="$out$id "
    done
    echo "$out" | sed 's/ $//'
}

_json() {
    printf '{"manager":"%s","version":"%s","rom":"%s","sdk":%s,"metamodule":"%s","capability":"%s","conflicts":"%s"}'
    printf '\n'
}

case "$1" in
    manager)      _manager ;;
    version)      _manager_version ;;
    rom)          _rom_type ;;
    metamodule)   _metamodule ;;
    capability)   _capability ;;
    boot-mode)    _boot_mode ;;
    conflicts)    _conflicts ;;
    json)
        printf '{"manager":"%s","version":"%s","rom":"%s","sdk":%s,"metamodule":"%s","capability":"%s","bootMode":"%s","conflicts":"%s"}\n' \
            "$(_manager)" "$(_manager_version)" "$(_rom_type)" \
            "$(getprop ro.build.version.sdk 2>/dev/null || echo 0)" \
            "$(_metamodule)" "$(_capability)" "$(_boot_mode)" "$(_conflicts)"
        ;;
    *)
        echo "用法: detector.sh manager|version|rom|metamodule|capability|boot-mode|conflicts|json"
        ;;
esac
