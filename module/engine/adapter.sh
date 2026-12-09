#!/system/bin/sh
# OmniFont - Adapter 调度
#
# 用法：sh adapter.sh manager|rom|<field>
#   manager      → 返回匹配的管理器 ID
#   rom          → 返回匹配的 ROM ID
#   strategy     → 返回挂载策略
#   font-dirs    → 字体目录（空格分隔）
#   font-xmls    → 配置文件（空格分隔）
#   protect      → 保护字体（空格分隔）
#   theme-chain  → 是否走 theme 链（1/0）
#   magic        → 管理器是否支持 magic mount（1/0）
#   has-post-mount → 是否执行 post-mount（1/0）

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}

_load_manager() {
    # 【关键】generic.sh 的 adapter_detect 永远成功。
    # 它按字典序排在 kernelsu/magisk 之前（a-g-k-m-s），如果不跳过，
    # 除 APatch 外的所有管理器都会被它截走。
    # 因此：先遍历全部具体适配器，generic 只作最后兜底。
    for f in "$MODDIR/adapters/managers/"*.sh; do
        [ -f "$f" ] || continue
        case "$(basename "$f")" in generic.sh) continue ;; esac
        unset ADAPTER_ID
        . "$f" 2>/dev/null
        if [ -n "$ADAPTER_ID" ] && adapter_detect 2>/dev/null; then
            echo "$ADAPTER_ID"
            return 0
        fi
    done
    echo "Generic"
}

_load_rom() {
    # 先跑具体 adapter（跳过 generic 兜底）
    for f in "$MODDIR/adapters/roms/"*.sh; do
        [ -f "$f" ] || continue
        case "$(basename "$f")" in generic.sh) continue ;; esac
        unset ROM_ID
        . "$f" 2>/dev/null
        if [ -n "$ROM_ID" ] && rom_detect 2>/dev/null; then
            echo "$ROM_ID"
            return 0
        fi
    done
    echo "Generic"
}

_mgr_id=$(_load_manager)
_rom_id=$(_load_rom)

case "$1" in
    manager)  echo "$_mgr_id" ;;
    rom)      echo "$_rom_id" ;;
    strategy)
        # ROM 决定挂载策略
        for f in "$MODDIR/adapters/roms/"*.sh; do
            [ -f "$f" ] || continue
            unset ROM_ID
            . "$f" 2>/dev/null
            [ "$ROM_ID" = "$_rom_id" ] && rom_strategy 2>/dev/null && exit 0
        done
        echo "module-mount"
        ;;
    font-dirs)
        for f in "$MODDIR/adapters/roms/"*.sh; do
            [ -f "$f" ] || continue
            unset ROM_ID
            . "$f" 2>/dev/null
            [ "$ROM_ID" = "$_rom_id" ] && rom_font_dirs 2>/dev/null && exit 0
        done
        echo "/system/fonts /system_ext/fonts /product/fonts"
        ;;
    font-xmls)
        for f in "$MODDIR/adapters/roms/"*.sh; do
            [ -f "$f" ] || continue
            unset ROM_ID
            . "$f" 2>/dev/null
            [ "$ROM_ID" = "$_rom_id" ] && rom_font_xmls 2>/dev/null && exit 0
        done
        echo "/system/etc/fonts.xml"
        ;;
    protect)
        for f in "$MODDIR/adapters/roms/"*.sh; do
            [ -f "$f" ] || continue
            unset ROM_ID
            . "$f" 2>/dev/null
            [ "$ROM_ID" = "$_rom_id" ] && rom_protect 2>/dev/null && exit 0
        done
        echo ""
        ;;
    theme-chain)
        for f in "$MODDIR/adapters/roms/"*.sh; do
            [ -f "$f" ] || continue
            unset ROM_ID
            . "$f" 2>/dev/null
            [ "$ROM_ID" = "$_rom_id" ] && rom_theme_chain 2>/dev/null && exit 0
        done
        echo "0"
        ;;
    magic)
        for f in "$MODDIR/adapters/managers/"*.sh; do
            [ -f "$f" ] || continue
            unset ADAPTER_ID
            . "$f" 2>/dev/null
            [ "$ADAPTER_ID" = "$_mgr_id" ] && adapter_magic_mount 2>/dev/null && exit 0
        done
        echo "0"
        ;;
    has-post-mount)
        for f in "$MODDIR/adapters/managers/"*.sh; do
            [ -f "$f" ] || continue
            unset ADAPTER_ID
            . "$f" 2>/dev/null
            [ "$ADAPTER_ID" = "$_mgr_id" ] && adapter_has_post_mount 2>/dev/null && exit 0
        done
        echo "0"
        ;;
    json)
        printf '{"manager":"%s","rom":"%s","strategy":"%s"}\n' \
            "$_mgr_id" "$_rom_id" "$(sh "$0" strategy 2>/dev/null)"
        ;;
    *)
        echo "用法: adapter.sh manager|rom|strategy|font-dirs|font-xmls|protect|theme-chain|magic|has-post-mount|json"
        ;;
esac
