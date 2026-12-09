#!/system/bin/sh
# OmniFont - 挂载入口（薄封装，转到 mount/core/apply.sh）
#
# 保留这个文件名是为了兼容已有的调用方（post-fs-data.sh / bin/mount.sh / omni.sh）。

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}
export MODDIR
exec sh "$MODDIR/mount/core/apply.sh" "$@"
