#!/system/bin/sh
# OmniFont - 环境探测（管理器 / 元模块 / ROM）
# 用法: sh bin/env.sh manager|metamodule|rom|json

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)

manager() {
    if [ -d /data/adb/ap ] || [ -f /data/adb/apd ] || command -v apd >/dev/null 2>&1; then
        echo "APatch"
    elif [ -d /data/adb/magisk ] || [ -f /data/adb/magisk/magisk ]; then
        echo "Magisk"
    elif [ -d /data/adb/ksu ] || [ -d /data/adb/ksunext ]; then
        # KernelSU 与 KernelSU-Next 共用目录，看 ksud 特征
        if [ -d /data/adb/ksunext ]; then echo "KernelSU-Next"; else echo "KernelSU"; fi
    else
        echo "Unknown"
    fi
}

metamodule() {
    for m in /data/adb/modules/*/module.prop; do
        [ -f "$m" ] || continue
        grep -q '^metamodule=1' "$m" 2>/dev/null && { echo true; return; }
    done
    echo false
}

metamodule_name() {
    for m in /data/adb/modules/*/module.prop; do
        [ -f "$m" ] || continue
        if grep -q '^metamodule=1' "$m" 2>/dev/null; then
            sed -n 's/^name=//p' "$m" 2>/dev/null | head -1
            return
        fi
    done
    echo ""
}

rom() {
    p=$(getprop ro.product.model 2>/dev/null)
    b=$(getprop ro.build.version.release 2>/dev/null)
    mi=$(getprop ro.miui.ui.version.name 2>/dev/null)
    os=$(getprop ro.mi.os.version.name 2>/dev/null)
    oplus=$(getprop ro.build.version.oplusrom 2>/dev/null)
    sam=$(getprop ro.build.version.oneui 2>/dev/null)

    if [ -n "$os" ] || [ -n "$mi" ]; then
        echo "HyperOS $os${mi:+ MIUI $mi} / $p"
    elif [ -n "$sam" ]; then
        echo "OneUI $sam / $p"
    elif [ -n "$oplus" ]; then
        echo "ColorOS/OOS $oplus / $p"
    else
        echo "Android $b / $p"
    fi
}

# 其他模块也在动字体的，属于潜在冲突
conflicts() {
    out=""
    for m in /data/adb/modules/*/; do
        [ -d "$m" ] || continue
        id=$(basename "$m")
        [ "$id" = "omnifont" ] && continue
        if [ -d "${m}system/fonts" ]; then
            out="$out${id}:fonts "
        elif [ -f "${m}system/etc/fonts.xml" ]; then
            out="$out${id}:fonts.xml "
        fi
    done
    echo "$out" | sed 's/ $//'
}

case "$1" in
    manager)     manager ;;
    conflicts)   conflicts ;;
    metamodule)  metamodule ;;
    metamodule-name) metamodule_name ;;
    rom)         rom ;;
    json)
        printf '{"manager":"%s","metamodule":%s,"metamoduleName":"%s","rom":"%s","sdk":%s,"conflicts":"%s"}\n' \
            "$(manager)" "$(metamodule)" "$(metamodule_name)" "$(rom)" \
            "$(getprop ro.build.version.sdk 2>/dev/null || echo 0)" "$(conflicts)"
        ;;
    *)
        echo "用法: env.sh manager|metamodule|metamodule-name|rom|json"
        ;;
esac
