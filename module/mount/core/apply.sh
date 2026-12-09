#!/system/bin/sh
# OmniFont Mount Core - 统一挂载入口（事务化）
#
# 用法：sh mount/core/apply.sh [--dry-run]
#
# 流程：
#   1. 读配置 → 生成计划
#   2. 选后端（按优先级 + 环境能力）
#   3. 写事务记录
#   4. 执行
#   5. 验证
#   6. 成功提交 / 失败回滚
#
# 输出：单行 JSON，带 txn 字段。

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/../.." 2>/dev/null && pwd)}
FONTS="$MODDIR/fonts"
CONFDIR="$MODDIR/config"
MT="$MODDIR/mount"
TXNDIR="$CONFDIR/txn"

_log() { sh "$MODDIR/core/log.sh" "$1" "$2" mount 2>/dev/null; }

_detect_backend() {
    # theme_copy 优先：HyperOS/MIUI 的字体链只认主题目录
    rom=$(sh "$MODDIR/engine/detector.sh" rom 2>/dev/null)
    case "$rom" in
        HyperOS|MIUI) echo "theme_copy"; return ;;
    esac
    # magic mount：模块 system 目录存在 + 管理器支持
    magic=$(sh "$MODDIR/engine/adapter.sh" magic 2>/dev/null)
    [ "$magic" = "1" ] && { echo "magic_mount"; return; }
    # 独立挂载：需显式开启
    r=$(sh "$MT/backend/standalone_bind.sh" detect 2>/dev/null)
    case "$r" in *'"available":true'*) echo "standalone_bind"; return ;; esac
    echo "unsupported"
}

_gen_plan() {
    # 输出 tab：slot<TAB>src<TAB>partition
    plan="$TXNDIR/plan.tsv"
    : > "$plan"
    # planner 内部已调 classifier，这里不再重复（省一轮 230 槽位扫描）
    PLAN_J=$(sh "$MODDIR/engine/planner.sh" 2>/dev/null)

    # 从 planner 的 JSON 里取 slot/src/partition
    printf '%s' "$PLAN_J" | sed 's/},{/}\n{/g' | while IFS= read -r item; do
        case "$item" in *'"slot"'*) ;; *) continue ;; esac
        slot=$(printf '%s' "$item" | sed -n 's/.*"slot":"\([^"]*\)".*/\1/p')
        src=$(printf '%s' "$item" | sed -n 's/.*"src":"\([^"]*\)".*/\1/p')
        part=$(printf '%s' "$item" | sed -n 's/.*"partition":"\([^"]*\)".*/\1/p')
        [ -n "$slot" ] && [ -n "$src" ] && printf '%s\t%s\t%s\n' "$slot" "$src" "${part:-system}"
    done > "$plan"
    echo "$plan"
}

case "$1" in
    --dry-run)
        mkdir -p "$TXNDIR" 2>/dev/null
        plan=$(_gen_plan)
        printf '{"ok":true,"dryRun":true,"backend":"%s","plan":"%s"}\n' \
            "$(_detect_backend)" "$plan"
        exit 0
        ;;
esac

mkdir -p "$TXNDIR" 2>/dev/null

# 当前配置摘要（决定是否需要重做）
cur=$(cat "$CONFDIR/current" 2>/dev/null | tr -d '\r\n ')
cjk=$(cat "$CONFDIR/cjk" 2>/dev/null | tr -d '\r\n ')
latin=$(cat "$CONFDIR/latin" 2>/dev/null | tr -d '\r\n ')
if [ -z "$cur$cjk$latin" ]; then
    printf '{"ok":true,"backend":"none","applied":0,"reason":"无配置"}\n'
    exit 0
fi

backend=$(_detect_backend)
txn="txn-$(date '+%s')-$$"

# 事务记录
printf 'txn=%s\nbackend=%s\nconfig=%s/%s/%s\ntime=%s\nphase=started\n' \
    "$txn" "$backend" "$cur" "$cjk" "$latin" "$(date '+%Y-%m-%d %H:%M:%S')" \
    > "$TXNDIR/current.txn" 2>/dev/null

_log info "挂载开始 txn=$txn backend=$backend"

case "$backend" in
    theme_copy)
        # 单字体复制：优先全局，其次中文，其次英文
        src="$cur"; [ -n "$src" ] || src="$cjk"; [ -n "$src" ] || src="$latin"
        out=$(sh "$MT/backend/theme_copy.sh" apply "$src" 2>/dev/null)
        case "$out" in
            *'"ok":true'*) ;;
            *)
                _log error "theme_copy 失败: $out"
                printf '{"ok":false,"txn":"%s","backend":"theme_copy","error":%s}\n' "$txn" \
                    "$(sh "$MODDIR/core/jstr.sh" "$out")"
                exit 1
                ;;
        esac
        ;;
    magic_mount)
        plan=$(_gen_plan)
        out=$(sh "$MT/backend/magic_mount.sh" apply "$plan" 2>/dev/null)
        case "$out" in
            *'"ok":true'*) ;;
            *)
                _log error "magic_mount 失败: $out"
                printf '{"ok":false,"txn":"%s","backend":"magic_mount","error":%s}\n' "$txn" \
                    "$(sh "$MODDIR/core/jstr.sh" "$out")"
                exit 1
                ;;
        esac
        ;;
    standalone_bind)
        src="$cur"; [ -n "$src" ] || src="$cjk"; [ -n "$src" ] || src="$latin"
        out=$(sh "$MT/backend/standalone_bind.sh" apply "$src" 2>/dev/null)
        case "$out" in
            *'"ok":true'*) ;;
            *)
                _log error "standalone_bind 失败: $out"
                printf '{"ok":false,"txn":"%s","backend":"standalone_bind","error":%s}\n' "$txn" \
                    "$(sh "$MODDIR/core/jstr.sh" "$out")"
                exit 1
                ;;
        esac
        ;;
    *)
        _log warn "无可用挂载后端，进入安全管理模式"
        printf '{"ok":false,"txn":"%s","backend":"unsupported","mode":"safe","error":"当前环境不支持挂载，管理功能可用"}\n' "$txn"
        exit 0
        ;;
esac

# ---- 验证 ----
verr=$(sh "$MT/backend/$backend.sh" verify 2>/dev/null)
case "$verr" in
    *'"ok":true'*) ;;
    *)
        _log error "验证失败: $verr，开始回滚"
        sh "$MT/backend/$backend.sh" rollback >/dev/null 2>&1
        printf '{"ok":false,"txn":"%s","backend":"%s","error":"验证失败，已回滚","detail":%s}\n' \
            "$txn" "$backend" "$(sh "$MODDIR/core/jstr.sh" "$verr")"
        exit 1
        ;;
esac

# 提交
sed 's/^phase=.*/phase=committed/' "$TXNDIR/current.txn" > "$TXNDIR/.t" 2>/dev/null && \
    mv -f "$TXNDIR/.t" "$TXNDIR/current.txn" 2>/dev/null

_log info "挂载完成 txn=$txn backend=$backend"
printf '{"ok":true,"txn":"%s","backend":"%s","verify":%s}\n' "$txn" "$backend" "$verr"
