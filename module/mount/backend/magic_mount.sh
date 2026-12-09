#!/system/bin/sh
# OmniFont Mount Backend - A 模式：管理器原生 magic mount
#
# 原理：把字体软链写进 $MODDIR/system/fonts/，由管理器在开机时 magic mount
# 到 /system/fonts/。本后端只负责生成结构，不自己 mount。
#
# 接口：apply / verify / rollback

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/../.." 2>/dev/null && pwd)}
FONTS="$MODDIR/fonts"
GEN="$MODDIR/system/fonts"

_apply() {
    # $1 = 计划文件（tab：slot<TAB>src<TAB>partition）
    plan="$1"
    mkdir -p "$GEN" 2>/dev/null

    # 先清上一轮软链（幂等），再建新的
    # 注意：清的是本模块生成的软链，不动真实文件
    for old in "$GEN"/*.ttf "$GEN"/*.otf "$GEN"/*.ttc; do
        [ -L "$old" ] && rm -f "$old" 2>/dev/null
    done

    n=0
    while IFS='	' read -r slot src part; do
        [ -n "$slot" ] && [ -n "$src" ] || continue
        [ -f "$FONTS/$src" ] || continue
        ln -sf "$FONTS/$src" "$GEN/$slot" 2>/dev/null && n=$((n + 1))
    done < "$plan"

    printf '{"ok":true,"backend":"magic_mount","applied":%d}\n' "$n"
}

_verify() {
    # 校验生成的软链全部有效
    ok=0; bad=0
    for f in "$GEN"/*.ttf "$GEN"/*.otf "$GEN"/*.ttc; do
        [ -e "$f" ] || continue
        ok=$((ok + 1))
        if [ ! -L "$f" ]; then bad=$((bad + 1)); continue; fi
        t=$(readlink -f "$f" 2>/dev/null)
        [ -n "$t" ] && [ -f "$t" ] || bad=$((bad + 1))
    done
    if [ "$bad" = "0" ] && [ "$ok" -gt 0 ]; then
        printf '{"ok":true,"backend":"magic_mount","slots":%d}\n' "$ok"
    else
        printf '{"ok":false,"backend":"magic_mount","slots":%d,"broken":%d}\n' "$ok" "$bad"
    fi
}

_rollback() {
    for old in "$GEN"/*.ttf "$GEN"/*.otf "$GEN"/*.ttc; do
        [ -L "$old" ] && rm -f "$old" 2>/dev/null
    done
    printf '{"ok":true,"backend":"magic_mount","rolledBack":true}\n'
}

case "$1" in
    apply)    _apply "$2" ;;
    verify)   _verify ;;
    rollback) _rollback ;;
    *)        echo "用法: magic_mount.sh apply <plan>|verify|rollback" ;;
esac
