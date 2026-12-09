#!/system/bin/sh
# OmniFont Core - 错误码
#
# 统一错误码，所有脚本用同一套。
# 格式：E_<模块>_<序号>
#
# 用法：sh core/error.sh <code>    # 输出「code: 描述」

E_OK=0

# 安装/配置
E_CFG_READ=1001
E_CFG_WRITE=1002
E_CFG_INVALID=1003

# 字体
E_FONT_MISSING=2001
E_FONT_CORRUPT=2002
E_FONT_FORMAT=2003
E_FONT_COVERAGE=2004
E_FONT_WEIGHT=2005

# 扫描/分类
E_SCAN_EMPTY=3001
E_SCAN_FAILED=3002
E_SLOT_UNKNOWN=3003

# 挂载
E_MOUNT_UNSUPPORTED=4001
E_MOUNT_FAILED=4002
E_MOUNT_VERIFY=4003
E_MOUNT_ROLLBACK=4004
E_MOUNT_NAMESPACE=4005
E_MOUNT_SELINUX=4006

# 开机
E_BOOT_INCOMPLETE=5001
E_BOOT_ROLLBACK=5002
E_BOOT_GUARD=5003

# 依赖/环境
E_DEP_MISSING=6001
E_PERM_DENIED=6002

_desc() {
    case "$1" in
        0)     echo "成功" ;;
        1001)  echo "配置读取失败" ;;
        1002)  echo "配置写入失败" ;;
        1003)  echo "配置内容非法" ;;
        2001)  echo "字体文件不存在" ;;
        2002)  echo "字体文件损坏" ;;
        2003)  echo "字体格式不支持" ;;
        2004)  echo "字符覆盖不足" ;;
        2005)  echo "字重不匹配" ;;
        3001)  echo "未扫描到字体槽位" ;;
        3002)  echo "扫描失败" ;;
        3003)  echo "槽位用途未知" ;;
        4001)  echo "当前环境不支持挂载" ;;
        4002)  echo "挂载失败" ;;
        4003)  echo "挂载验证失败" ;;
        4004)  echo "回滚失败" ;;
        4005)  echo "挂载命名空间不可见" ;;
        4006)  echo "SELinux 拒绝访问" ;;
        5001)  echo "上次开机未完成" ;;
        5002)  echo "已回滚字体配置" ;;
        5003)  echo "开机守卫异常" ;;
        6001)  echo "缺少依赖工具" ;;
        6002)  echo "权限不足" ;;
        *)     echo "未知错误" ;;
    esac
}

case "$1" in
    list)
        for c in 1001 1002 1003 2001 2002 2003 2004 2005 3001 3002 3003 \
                 4001 4002 4003 4004 4005 4006 5001 5002 5003 6001 6002; do
            printf '%s: %s\n' "$c" "$(_desc "$c")"
        done
        ;;
    "")
        echo "用法: error.sh <code>|list"
        ;;
    *)
        printf '%s: %s\n' "$1" "$(_desc "$1")"
        ;;
esac
