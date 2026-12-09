#!/system/bin/sh
# OmniFont - ROM Adapter: Xiaomi MIUI

ROM_ID="MIUI"

rom_detect() {
    [ -n "$(getprop ro.miui.ui.version.name 2>/dev/null)" ] && return 0
    return 1
}

rom_font_dirs() { echo "/system/fonts /system_ext/fonts /product/fonts"; }
rom_font_xmls() { echo "/system/etc/fonts.xml /system_ext/etc/fonts.xml /product/etc/fonts.xml"; }
rom_strategy() { echo "theme-copy"; }
rom_theme_chain() { echo "1"; }
rom_protect() { echo "MiSansVF_Overlay.ttf Emoji.ttf NotoColorEmoji.ttf"; }
