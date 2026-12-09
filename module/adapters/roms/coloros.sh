#!/system/bin/sh
# OmniFont - ROM Adapter: OPPO ColorOS / OnePlus OxygenOS（共用基础）

ROM_ID="ColorOS"

rom_detect() { [ -n "$(getprop ro.build.version.oplusrom 2>/dev/null)" ] && return 0; return 1; }
rom_font_dirs() { echo "/system/fonts /system_ext/fonts /product/fonts /my_product/fonts /my_stock/fonts"; }
rom_font_xmls() { echo "/system/etc/fonts.xml /system_ext/etc/fonts.xml /product/etc/fonts.xml /my_product/etc/fonts.xml"; }
rom_strategy() { echo "module-mount"; }
rom_theme_chain() { echo "0"; }
rom_protect() { echo "NotoColorEmoji.ttf OplusColorEmoji.ttf"; }
