#!/system/bin/sh
# OmniFont - 安装初始化
#
# Root managers may invoke this script even when an outer ZIP was incorrectly
# nested or omitted files. Validate the payload before changing module state.

# ---- 模块路径 ----
if [ -z "$MODDIR" ] || [ ! -d "$MODDIR" ]; then
    if [ -n "$MODPATH" ] && [ -d "$MODPATH" ]; then
        MODDIR="$MODPATH"
    else
        MODDIR=${0%/*}
        [ -d "$MODDIR" ] || MODDIR=$(pwd)
    fi
fi

# ---- 安装包完整性门禁 ----
_required_files="
module.prop
core/preflight.sh
core/jstr.sh
core/log.sh
core/v4/manager-detect.sh
core/v4/manager-capabilities.sh
core/xiaomi/profile.sh
core/xiaomi/plan.sh
core/xiaomi/apply.sh
core/xiaomi/legacy-boot-gate.sh
mount/core/apply.sh
mount/backend/theme_copy.sh
mount/backend/magic_mount.sh
mount/backend/standalone_bind.sh
engine/mount-engine.sh
engine/boot-guard.sh
engine/adapter.sh
engine/detector.sh
engine/planner.sh
engine/classifier.sh
engine/lang.sh
bin/lib-sfnt.sh
bin/ttc.sh
font/engine.sh
font/rename.sh
post-fs-data.sh
post-mount.sh
service.sh
uninstall.sh
"
for rel in $_required_files; do
    [ -n "$rel" ] || continue
    if [ ! -s "$MODDIR/$rel" ]; then
        msg="安装包缺少关键文件：$rel，请重新下载完整 OmniFont ZIP，勿继续刷写。"
        if command -v ui_print >/dev/null 2>&1; then ui_print "! $msg"; else echo "$msg" >&2; fi
        return 1 2>/dev/null || exit 1
    fi
done
if ! grep -q '^id=omnifont$' "$MODDIR/module.prop" 2>/dev/null; then
    msg="module.prop 身份校验失败，拒绝安装。"
    if command -v ui_print >/dev/null 2>&1; then ui_print "! $msg"; else echo "$msg" >&2; fi
    return 1 2>/dev/null || exit 1
fi

# ---- 目录 ----
mkdir -p "$MODDIR/config" "$MODDIR/fonts" "$MODDIR/backup" "$MODDIR/system/fonts" 2>/dev/null
mkdir -p "$MODDIR/core" "$MODDIR/font" "$MODDIR/mount" "$MODDIR/safety" 2>/dev/null

# ---- 权限 ----
chmod -R 0755 "$MODDIR/bin" "$MODDIR/engine" "$MODDIR/adapters" \
             "$MODDIR/core" "$MODDIR/font" "$MODDIR/mount" "$MODDIR/safety" 2>/dev/null
chmod 0755 "$MODDIR"/*.sh 2>/dev/null
chmod 0644 "$MODDIR/module.prop" 2>/dev/null
chmod 0755 "$MODDIR/fonts" "$MODDIR/config" "$MODDIR/backup" "$MODDIR/system/fonts" 2>/dev/null

# ---- 升级迁移：保留字体库、配置与原始备份 ----
# Magisk/KSU 更新时常先解压到 modules_update，再由管理器切换目录。
# 只从旧模块目录复制目标端缺失的项目，绝不覆盖新包或用户现有数据。
_OLD_MODDIR=/data/adb/modules/omnifont
_copy_missing() {
    _srcdir="$1"
    _dstdir="$2"
    _kind="$3"
    [ -d "$_srcdir" ] || return 0
    mkdir -p "$_dstdir" 2>/dev/null || return 1
    for _item in "$_srcdir"/* "$_srcdir"/.[!.]* "$_srcdir"/..?*; do
        [ -e "$_item" ] || [ -L "$_item" ] || continue
        _base=${_item##*/}
        if [ "$_kind" = "config" ]; then
            case "$_base" in
                boot-state|booting|txn|mount-txn|manual|xiaomi-runtime-overlay.state|xiaomi-legacy-rollback-pending.tsv|*.tmp|*.tmp.*|.plan.tmp|.plan.tmp.*|scan-cache.*|class-cache.*) continue ;;
            esac
        fi
        [ -e "$_dstdir/$_base" ] || [ -L "$_dstdir/$_base" ] || \
            cp -a "$_item" "$_dstdir/" 2>/dev/null
    done
}
if [ -d "$_OLD_MODDIR" ] && [ "$_OLD_MODDIR" != "$MODDIR" ]; then
    _copy_missing "$_OLD_MODDIR/fonts" "$MODDIR/fonts" fonts
    _copy_missing "$_OLD_MODDIR/config" "$MODDIR/config" config
    _copy_missing "$_OLD_MODDIR/backup" "$MODDIR/backup" backup
fi
[ -d /data/adb/omnifont/vault/fonts ] && \
    _copy_missing /data/adb/omnifont/vault/fonts "$MODDIR/fonts" fonts

date '+%Y-%m-%d %H:%M:%S' > "$MODDIR/config/installed_at" 2>/dev/null

# return 而非 exit（被 source 时不终止父安装器）
return 0 2>/dev/null || exit 0
