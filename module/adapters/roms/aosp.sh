#!/system/bin/sh
# OmniFont - ROM Adapter: AOSP
#
# 字体链：直接读 /system/fonts/*.ttf
# 策略：module-mount（模块 system/fonts 软链，管理器 magic mount）

ROM_ID="AOSP"

rom_detect() { return 0; }   # 兜底匹配

rom_font_dirs() {
    echo "/system/fonts /system_ext/fonts /product/fonts"
}

rom_font_xmls() {
    echo "/system/etc/fonts.xml /system_ext/etc/fonts.xml /product/etc/fonts.xml"
}

rom_strategy() { echo "module-mount"; }
rom_theme_chain() { echo "0"; }
rom_protect() { echo "NotoColorEmoji.ttf Emoji.ttf"; }
