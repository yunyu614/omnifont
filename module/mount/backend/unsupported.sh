#!/system/bin/sh
# OmniFont Mount Backend - C 模式：安全管理（不挂载）
#
# 当 A/B 都不可用时使用。
# 不执行任何系统字体替换，但保留全部管理能力：
#   字体库、扫描、分类、预览、体检、备份、诊断。
#
# 接口：apply / verify / rollback（全部返回"未执行"）

_apply() {
    echo '{"ok":false,"backend":"unsupported","mode":"safe","error":"当前环境不支持字体挂载，管理功能仍可用"}'
}

_verify() {
    echo '{"ok":true,"backend":"unsupported","mounted":false}'
}

_rollback() {
    echo '{"ok":true,"backend":"unsupported","nothingToRollback":true}'
}

case "$1" in
    apply)    _apply ;;
    verify)   _verify ;;
    rollback) _rollback ;;
    *)        echo "用法: unsupported.sh apply|verify|rollback" ;;
esac
