#!/system/bin/sh
# Read-only Android font/configuration inventory. Never edits XML or mounts files.

# These paths are candidate declarations, not the FontManager loading order.
OFV4_CONFIG_CANDIDATES="/system/etc/fonts.xml /system/etc/font_fallback.xml /system/etc/fonts_customization.xml /system_ext/etc/fonts.xml /system_ext/etc/font_fallback.xml /system_ext/etc/fonts_customization.xml /product/etc/fonts.xml /product/etc/font_fallback.xml /product/etc/fonts_customization.xml /vendor/etc/fonts.xml /vendor/etc/font_fallback.xml /vendor/etc/fonts_customization.xml /odm/etc/fonts.xml /odm/etc/font_fallback.xml /odm/etc/fonts_customization.xml \
/product/etc/mi_fonts_customization.xml /system_ext/etc/hyper_fonts.xml /system_ext/etc/hyper_font_fallback.xml /product/etc/hyper_fonts.xml /system/etc/hyper_fonts.xml"
OFV4_FONT_DIR_CANDIDATES="/system/fonts /system_ext/fonts /product/fonts /vendor/fonts /odm/fonts /data/system/theme/fonts /data/fonts/files"

_ofv4_sha256() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" 2>/dev/null | awk '{print $1}'
    elif command -v toybox >/dev/null 2>&1; then
        toybox sha256sum "$1" 2>/dev/null | awk '{print $1}'
    else
        printf 'unavailable'
    fi
}

ofv4_profile_inventory() {
    OFV4_FONT_CONFIGS=""
    OFV4_FONT_CONFIG_HASHES=""
    OFV4_FONT_DIRS=""
    OFV4_FONT_LINKS=""
    OFV4_MOUNTINFO=""
    OFV4_MOUNTINFO_STATUS=unavailable
    OFV4_MOUNT_NAMESPACE=unknown
    OFV4_METAMODULE=none
    OFV4_BUILD_DEVICE=$(getprop ro.product.device 2>/dev/null)
    OFV4_BUILD_MANUFACTURER=$(getprop ro.product.manufacturer 2>/dev/null)
    OFV4_BUILD_INCREMENTAL=$(getprop ro.build.version.incremental 2>/dev/null)

    for f in $OFV4_CONFIG_CANDIDATES; do
        if [ -f "$f" ]; then
            hash=$(_ofv4_sha256 "$f")
            [ -n "$OFV4_FONT_CONFIGS" ] && OFV4_FONT_CONFIGS="$OFV4_FONT_CONFIGS;"
            [ -n "$OFV4_FONT_CONFIG_HASHES" ] && OFV4_FONT_CONFIG_HASHES="$OFV4_FONT_CONFIG_HASHES;"
            OFV4_FONT_CONFIGS="$OFV4_FONT_CONFIGS$f"
            OFV4_FONT_CONFIG_HASHES="$OFV4_FONT_CONFIG_HASHES$f=$hash"
        fi
    done

    for d in $OFV4_FONT_DIR_CANDIDATES; do
        if [ -d "$d" ]; then
            [ -n "$OFV4_FONT_DIRS" ] && OFV4_FONT_DIRS="$OFV4_FONT_DIRS;"
            OFV4_FONT_DIRS="$OFV4_FONT_DIRS$d"
        fi
    done

    for f in /system/fonts/Roboto-Regular.ttf /system/fonts/NotoSansCJK-Regular.ttc /system/fonts/NotoSansCJK-VF.ttf /system_ext/fonts/Roboto-Regular.ttf /data/system/theme/fonts/Roboto-Regular.ttf /data/system/theme/fonts/MiSansVF.ttf; do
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

    namespace_path=${OFV4_MOUNT_NAMESPACE_PATH:-/proc/self/ns/mnt}
    if [ -r "$namespace_path" ] || [ -L "$namespace_path" ]; then
        namespace_id=$(readlink "$namespace_path" 2>/dev/null)
        [ -n "$namespace_id" ] && OFV4_MOUNT_NAMESPACE=$namespace_id
    fi

    mountinfo_path=${OFV4_MOUNTINFO_PATH:-/proc/self/mountinfo}
    if [ -r "$mountinfo_path" ]; then
        OFV4_MOUNTINFO=$(awk '$5 == "/" || $5 ~ "^/(system|system_ext|product|vendor|odm)(/|$)" || $5 ~ "^/data/system/theme(/|$)" { if (++matched <= 20000) print; else { print "OMNIFONT_MOUNTINFO_CAPTURE_TRUNCATED"; exit; } }' "$mountinfo_path" 2>/dev/null)
        OFV4_MOUNTINFO_STATUS=filtered-target-relevant
    fi
    export OFV4_FONT_CONFIGS OFV4_FONT_CONFIG_HASHES OFV4_FONT_DIRS OFV4_FONT_LINKS
    export OFV4_METAMODULE OFV4_MOUNTINFO OFV4_MOUNTINFO_STATUS OFV4_MOUNT_NAMESPACE OFV4_BUILD_DEVICE OFV4_BUILD_MANUFACTURER OFV4_BUILD_INCREMENTAL
}
