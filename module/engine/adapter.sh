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
            ADAPTER_FILE="$f"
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

# 能力矩阵：只报告实际探测到的，未验证的一律标明
_capability() {
    m=$(_load_manager)
    # 加载匹配到的 adapter 拿版本与能力
    ADAPTER_FILE=""
    _load_manager >/dev/null 2>&1
    af="$ADAPTER_FILE"
    [ -n "$af" ] && . "$af" 2>/dev/null

    ver=$(adapter_version 2>/dev/null | head -1)
    [ -n "$ver" ] || ver="unknown"

    # 模块 API：管理器目录存在与否
    api="unknown"
    case "$m" in
        Magisk)     [ -d /data/adb/magisk ] && api="magisk-module" ;;
        KernelSU)   [ -d /data/adb/ksu ] && api="ksu-module" ;;
        KernelSU-Next) [ -d /data/adb/ksunext ] && api="ksu-module" ;;
        SukiSU)     api="ksu-module" ;;
        APatch)     [ -d /data/adb/ap ] && api="ap-module" ;;
        Generic)    api="none" ;;
    esac

    # metamodule
    mm=0; mmt=""
    [ -d /data/adb/modules/hybrid_mount ] && { mm=1; mmt="hybrid_mount"; }
    [ -d /data/adb/modules/magic_mount ] && { mm=1; mmt="${mmt:+$mmt,}magic_mount"; }

    # SELinux
    se=$(getenforce 2>/dev/null || echo unknown)

    # 系统挂载能力：看 metamodule / 管理器是否提供映射能力，
    # 不看「当前模块目录里有没有已经生成好的软链」——
    # 那只反映「有没有配置过」，不反映「能不能挂载」。
    # 真机验证时这个误判会让 capability 在全新安装上报 unsupported。
    sysmount=0
    [ "$mm" = "1" ] && sysmount=1
    if [ "$sysmount" = "0" ]; then
        for f in "$MODDIR"/system/fonts/*.ttf "$MODDIR"/system/fonts/*.otf "$MODDIR"/system/fonts/*.ttc; do
            [ -L "$f" ] && { sysmount=1; break; }
        done
    fi

    # 支持等级：只有容器模拟过，没有真机
    level="capability_detected"
    reason=""
    backend=$(adapter_strategy 2>/dev/null || echo unknown)
    # 是否在真机上：/data/adb/modules 存在且本模块在 /data/adb/modules/<id> 下
    ondevice=0
    if [ -d /data/adb/modules ] && [ -d /system/bin ] && [ -f /system/build.prop ]; then
        case "$MODDIR" in
            /data/adb/modules/*) ondevice=1 ;;
        esac
    fi
    case "$m" in
        Generic) level="unsupported"; reason="未检测到任何受支持的 Root 管理器"; backend="unsupported" ;;
        *)
            if [ "$ondevice" = "1" ]; then
                level="device_tested"
                reason="已在真机检测到管理器，本机 capability 探测通过"
            else
                level="container_tested"
                reason="容器环境，真机未验证"
            fi
            ;;
    esac
    [ "$se" = "Enforcing" ] && [ "$sysmount" = "0" ] && { level="unsupported"; reason="Enforcing 且无 system 挂载点"; }

    printf '{"ok":true,"manager":"%s","manager_version":"%s","module_api":"%s","metamodule_detected":%s,"metamodule_type":"%s","system_mount":%s,"selinux":"%s","backend":"%s","support_level":"%s","reason":"%s"}\n' \
        "$m" "$ver" "$api" "$mm" "$mmt" "$sysmount" "$se" \
        "$backend" "$level" "$reason"
}

case "$1" in
    capability) _capability ;;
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
