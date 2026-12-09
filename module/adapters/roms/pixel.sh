#!/system/bin/sh
# OmniFont - ROM Adapter: Google Pixel

ROM_ID="Pixel"

rom_detect() {
    b=$(getprop ro.product.brand 2>/dev/null | tr 'A-Z' 'a-z')
    [ "$b" = "google" ] && return 0
    return 1
}

rom_font_dirs() { echo "/system/fonts /system_ext/fonts /product/fonts"; }
rom_font_xmls() { echo "/system/etc/fonts.xml /system_ext/etc/fonts.xml /product/etc/fonts.xml"; }
rom_strategy() { echo "module-mount"; }
rom_theme_chain() { echo "0"; }
rom_protect() { echo "NotoColorEmoji.ttf Emoji.ttf"; }
