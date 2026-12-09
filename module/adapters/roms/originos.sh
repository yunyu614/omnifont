#!/system/bin/sh
# OmniFont - ROM Adapter: vivo OriginOS

ROM_ID="OriginOS"

rom_detect() {
    v=$(getprop ro.vivo.os.build.display.id 2>/dev/null)
    case "$v" in *[Oo]rigin*|*[Oo]riginOS*) return 0 ;; esac
    b=$(getprop ro.product.brand 2>/dev/null | tr 'A-Z' 'a-z')
    [ "$b" = "vivo" ] || [ "$b" = "iqoo" ] && return 0
    return 1
}

rom_font_dirs() { echo "/system/fonts /system_ext/fonts /product/fonts /my_product/fonts"; }
rom_font_xmls() { echo "/system/etc/fonts.xml /system_ext/etc/fonts.xml /product/etc/fonts.xml"; }
rom_strategy() { echo "module-mount"; }
rom_theme_chain() { echo "0"; }
rom_protect() { echo "NotoColorEmoji.ttf"; }
