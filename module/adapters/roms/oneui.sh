#!/system/bin/sh
# OmniFont - ROM Adapter: Samsung One UI

ROM_ID="OneUI"

rom_detect() { [ -n "$(getprop ro.build.version.oneui 2>/dev/null)" ] && return 0; return 1; }
rom_font_dirs() { echo "/system/fonts /product/fonts"; }
rom_font_xmls() { echo "/system/etc/fonts.xml /product/etc/fonts.xml"; }
rom_strategy() { echo "module-mount"; }
rom_theme_chain() { echo "0"; }
rom_protect() { echo "NotoColorEmoji.ttf SamsungColorEmoji.ttf"; }
