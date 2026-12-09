#!/system/bin/sh
# OmniFont - ROM Adapter: OnePlus OxygenOS
# 与 ColorOS 同源（ColorOS 底层），但品牌/版本属性不同，单独识别。

ROM_ID="OxygenOS"

rom_detect() {
    # 一加：ro.build.version.oplusrom 存在且品牌是 oneplus
    b=$(getprop ro.product.brand 2>/dev/null | tr 'A-Z' 'a-z')
    [ "$b" = "oneplus" ] && return 0
    return 1
}

rom_font_dirs() { echo "/system/fonts /system_ext/fonts /product/fonts /my_product/fonts /my_stock/fonts"; }
rom_font_xmls() { echo "/system/etc/fonts.xml /system_ext/etc/fonts.xml /product/etc/fonts.xml /my_product/etc/fonts.xml"; }
rom_strategy() { echo "module-mount"; }
rom_theme_chain() { echo "0"; }
rom_protect() { echo "NotoColorEmoji.ttf OplusColorEmoji.ttf"; }
