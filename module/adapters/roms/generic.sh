#!/system/bin/sh
# OmniFont - ROM Adapter: Generic（未识别 ROM）
#
# 保守：只做 module-mount，不动 theme 链。

ROM_ID="Generic"

rom_detect() { return 0; }
rom_font_dirs() { echo "/system/fonts /system_ext/fonts /product/fonts /vendor/fonts /odm/fonts"; }
rom_font_xmls() { echo "/system/etc/fonts.xml /system_ext/etc/fonts.xml /product/etc/fonts.xml /vendor/etc/fonts.xml /odm/etc/fonts.xml"; }
rom_strategy() { echo "module-mount"; }
rom_theme_chain() { echo "0"; }
rom_protect() { echo "NotoColorEmoji.ttf Emoji.ttf"; }
