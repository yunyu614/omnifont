#!/system/bin/sh
# OmniFont - ROM Adapter: 魅族 Flyme

ROM_ID="Flyme"

rom_detect() {
    d=$(getprop ro.build.display.id 2>/dev/null)
    case "$d" in *[Ff]lyme*) return 0 ;; esac
    return 1
}

rom_font_dirs() { echo "/system/fonts /product/fonts"; }
rom_font_xmls() { echo "/system/etc/fonts.xml /product/etc/fonts.xml"; }
rom_strategy() { echo "module-mount"; }
rom_theme_chain() { echo "0"; }
rom_protect() { echo "NotoColorEmoji.ttf"; }
