#!/system/bin/sh
# OmniFont - ROM Adapter: AOSP
#
# 字体链：直接读 /system/fonts/*.ttf
# 策略：module-mount（模块 system/fonts 软链，管理器 magic mount）

ROM_ID="AOSP"

rom_detect() {
    # 有厂商特征就不算 AOSP（否则 adapter 字典序会抢先匹配）
    [ -n "$(getprop ro.mi.os.version.name 2>/dev/null)" ] && return 1
    [ -n "$(getprop ro.miui.ui.version.name 2>/dev/null)" ] && return 1
    [ -n "$(getprop ro.build.version.oneui 2>/dev/null)" ] && return 1
    [ -n "$(getprop ro.build.version.oplusrom 2>/dev/null)" ] && return 1
    b=$(getprop ro.product.brand 2>/dev/null | tr 'A-Z' 'a-z')
    case "$b" in google|oneplus|vivo|iqoo|meizu) return 1 ;; esac
    d=$(getprop ro.build.display.id 2>/dev/null)
    case "$d" in *[Ff]lyme*) return 1 ;; esac
    return 0
}

rom_font_dirs() {
    echo "/system/fonts /system_ext/fonts /product/fonts"
}

rom_font_xmls() {
    echo "/system/etc/fonts.xml /system_ext/etc/fonts.xml /product/etc/fonts.xml"
}

rom_strategy() { echo "module-mount"; }
rom_theme_chain() { echo "0"; }
rom_protect() { echo "NotoColorEmoji.ttf Emoji.ttf"; }
