#!/system/bin/sh
# Read-only Android font configuration inventory. Never edits XML or mounts files.

OFV4_CONFIG_CANDIDATES="/system/etc/fonts.xml /system/etc/font_fallback.xml /system/etc/fonts_customization.xml /system_ext/etc/fonts.xml /product/etc/fonts_customization.xml /vendor/etc/fonts.xml /data/system/theme/fonts.xml /data/system/theme/fonts"

ofv4_profile_inventory() {
    OFV4_FONT_CONFIGS=""
    OFV4_FONT_DIRS=""
    OFV4_FONT_LINKS=""
    OFV4_METAMODULE=none

    for f in $OFV4_CONFIG_CANDIDATES; do
        if [ -f "$f" ]; then
            [ -n "$OFV4_FONT_CONFIGS" ] && OFV4_FONT_CONFIGS="$OFV4_FONT_CONFIGS;"
            OFV4_FONT_CONFIGS="$OFV4_FONT_CONFIGS$f"
        fi
    done

    for d in /system/fonts /system_ext/fonts /product/fonts /vendor/fonts /data/system/theme/fonts; do
        if [ -d "$d" ]; then
            [ -n "$OFV4_FONT_DIRS" ] && OFV4_FONT_DIRS="$OFV4_FONT_DIRS;"
            OFV4_FONT_DIRS="$OFV4_FONT_DIRS$d"
        fi
    done

    for f in /system/fonts/Roboto-Regular.ttf /system/fonts/NotoSansCJK-Regular.ttc /data/system/theme/fonts/Roboto-Regular.ttf /data/system/theme/fonts/MiSansVF.ttf; do
        if [ -L "$f" ]; then
            target=$(readlink "$f" 2>/dev/null)
            [ -n "$OFV4_FONT_LINKS" ] && OFV4_FONT_LINKS="$OFV4_FONT_LINKS;"
            OFV4_FONT_LINKS="$OFV4_FONT_LINKS$f -> $target"
        fi
    done

    if [ -L /data/adb/metamodule ]; then
        OFV4_METAMODULE=$(readlink /data/adb/metamodule 2>/dev/null)
    elif [ -d /data/adb/metamodule ]; then
        OFV4_METAMODULE=directory
    fi
    export OFV4_FONT_CONFIGS OFV4_FONT_DIRS OFV4_FONT_LINKS OFV4_METAMODULE
}
