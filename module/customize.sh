#!/system/bin/sh
# OmniFont - 安装初始化
#
# 缺陷修复记录：
#   1. 模块路径优先用管理器导出的 $MODDIR，其次 $0 截断，最后 pwd 兜底
#   2. 结尾用 return 而非 exit：被 source 时不会终止父安装器；
#      被 sh 直接执行时 return 等价 exit
#   3. 目录权限 0755 而非 0777（不需要 world-writable，减少攻击面）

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
# Root managers may still invoke customize.sh even when an outer ZIP was
# incorrectly nested or omitted critical engine files. Reject before setup.
_required_files="
module.prop
core/preflight.sh
core/v4/manager-detect.sh
core/v4/manager-capabilities.sh
mount/core/apply.sh
mount/backend/theme_copy.sh
mount/backend/magic_mount.sh
engine/mount-engine.sh
engine/boot-guard.sh
engine/adapter.sh
font/engine.sh
font/rename.sh
post-fs-data.sh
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
grep -q '^id=omnifont
mkdir -p "$MODDIR/config" "$MODDIR/fonts" "$MODDIR/backup" "$MODDIR/system/fonts" 2>/dev/null
mkdir -p "$MODDIR/core" "$MODDIR/font" "$MODDIR/mount" "$MODDIR/safety" 2>/dev/null

# ---- 权限 ----
chmod -R 0755 "$MODDIR/bin" "$MODDIR/engine" "$MODDIR/adapters" \
             "$MODDIR/core" "$MODDIR/font" "$MODDIR/mount" "$MODDIR/safety" 2>/dev/null
chmod 0755 "$MODDIR"/*.sh 2>/dev/null
chmod 0644 "$MODDIR/module.prop" 2>/dev/null
# 目录：所有者可写即可，不需要 world-writable
chmod 0755 "$MODDIR/fonts" "$MODDIR/config" "$MODDIR/backup" "$MODDIR/system/fonts" 2>/dev/null

# ---- 升级迁移：从旧位置搬字体 ----
[ -d /data/adb/modules/omnifont/fonts ] && \
    cp -an /data/adb/modules/omnifont/fonts/. "$MODDIR/fonts/" 2>/dev/null
[ -d /data/adb/omnifont/vault/fonts ] && \
    cp -an /data/adb/omnifont/vault/fonts/. "$MODDIR/fonts/" 2>/dev/null

date '+%Y-%m-%d %H:%M:%S' > "$MODDIR/config/installed_at" 2>/dev/null

# return 而非 exit（被 source 时不终止父安装器）
return 0 2>/dev/null || exit 0
 "$MODDIR/module.prop" 2>/dev/null || {
    msg="module.prop 身份校验失败，拒绝安装。"
    if command -v ui_print >/dev/null 2>&1; then ui_print "! $msg"; else echo "$msg" >&2; fi
    return 1 2>/dev/null || exit 1
}

# ---- 目录 ----
mkdir -p "$MODDIR/config" "$MODDIR/fonts" "$MODDIR/backup" "$MODDIR/system/fonts" 2>/dev/null
mkdir -p "$MODDIR/core" "$MODDIR/font" "$MODDIR/mount" "$MODDIR/safety" 2>/dev/null

# ---- 权限 ----
chmod -R 0755 "$MODDIR/bin" "$MODDIR/engine" "$MODDIR/adapters" \
             "$MODDIR/core" "$MODDIR/font" "$MODDIR/mount" "$MODDIR/safety" 2>/dev/null
chmod 0755 "$MODDIR"/*.sh 2>/dev/null
chmod 0644 "$MODDIR/module.prop" 2>/dev/null
# 目录：所有者可写即可，不需要 world-writable
chmod 0755 "$MODDIR/fonts" "$MODDIR/config" "$MODDIR/backup" "$MODDIR/system/fonts" 2>/dev/null

# ---- 升级迁移：从旧位置搬字体 ----
[ -d /data/adb/modules/omnifont/fonts ] && \
    cp -an /data/adb/modules/omnifont/fonts/. "$MODDIR/fonts/" 2>/dev/null
[ -d /data/adb/omnifont/vault/fonts ] && \
    cp -an /data/adb/omnifont/vault/fonts/. "$MODDIR/fonts/" 2>/dev/null

date '+%Y-%m-%d %H:%M:%S' > "$MODDIR/config/installed_at" 2>/dev/null

# return 而非 exit（被 source 时不终止父安装器）
return 0 2>/dev/null || exit 0
