#!/system/bin/sh
# OmniFont - ROM Adapter: Xiaomi HyperOS
#
# 字体链：
#   SystemUI 读 /data/system/fonts/theme_webview/Roboto-Regular.ttf
#   → 指向 /data/system/theme/fonts/Roboto-Regular.ttf
# 策略：theme-copy（复制单文件）

ROM_ID="HyperOS"

rom_detect() {
    [ -n "$(getprop ro.mi.os.version.name 2>/dev/null)" ] && return 0
    return 1
}

rom_font_dirs() {
    echo "/system/fonts /system_ext/fonts /product/fonts /mi_ext/fonts"
}

rom_font_xmls() {
    echo "/system/etc/fonts.xml /system_ext/etc/fonts.xml /product/etc/fonts.xml /system_ext/etc/hyper_fonts.xml /product/etc/fonts_customization.xml"
}

# theme-copy：单文件替换
rom_strategy() { echo "theme-copy"; }

# 是否支持 theme_webview 链
rom_theme_chain() { echo "1"; }

# 保护字体（不自动替换）
rom_protect() {
    echo "MiSansVF_Overlay.ttf Emoji.ttf NotoColorEmoji.ttf MitypeClock.ttf"
}
