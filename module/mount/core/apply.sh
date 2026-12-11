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
    # K100PM / songyuan / Android 17 has an observed but incomplete runtime map.
    # Keep it on the dedicated fail-closed route; never fall back to theme-copy.
    OFX_TEST_SOURCE_ONLY=1 . "$MODDIR/core/xiaomi/profile.sh" 2>/dev/null
    ofx_detect
    # Route a known codename/model to the guard even if ROM/SDK detection is
    # incomplete. The guard itself checks the exact observed build tuple.
    if ! . "$MODDIR/core/xiaomi/legacy-boot-gate.sh" 2>/dev/null || ofx_is_k100pm "$OFX_DEVICE" "$OFX_MODEL"; then
        echo "xiaomi_runtime_overlay"
        return
    fi
    rom=$(sh "$MODDIR/engine/detector.sh" rom 2>/dev/null)
    case "$rom" in
        HyperOS|MIUI) echo "theme_copy"; return ;;
        *) echo "unsupported"; return ;;
    esac

    manager=$(sh "$MODDIR/engine/adapter.sh" manager 2>/dev/null)
    case "$manager" in
        Magisk)
            magic=$(sh "$MODDIR/engine/adapter.sh" magic 2>/dev/null)
            [ "$magic" = "1" ] && { echo "magic_mount"; return; }
            ;;
        KernelSU|KernelSU-Next|SukiSU|APatch)
            . "$MODDIR/core/v4/manager-detect.sh" 2>/dev/null
            . "$MODDIR/core/v4/manager-capabilities.sh" 2>/dev/null
            ofv4_detect_manager
            ofv4_detect_manager_capabilities
            case "$OFV4_PROVIDER_VALIDATION:$OFV4_PROVIDER_DISABLED:$OFV4_PROVIDER_SKIP_MOUNT:$OFV4_PROVIDER_REMOVE_PENDING" in
                metadata-confirmed:false:false:false) echo "magic_mount"; return ;;
            esac
            ;;
    esac

    # standalone_bind is probe-only: it cannot replace the real font slots safely.
    echo "unsupported"
}
_gen_plan() {
    # 输出 tab：slot<TAB>src<TAB>partition
    plan="$TXNDIR/plan.tsv"
    : > "$plan"
    # planner 直接出 tsv，省掉一次 JSON 解析
    sh "$MODDIR/engine/planner.sh" tsv 2>/dev/null > "$plan"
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

# Direct boot-time and manager-triggered mounts share the same lock as WebUI
# apply/rollback commands. Nested calls inherit OMNI_LOCK_HELD from omni.sh.
if [ "${OMNI_LOCK_HELD:-0}" != "1" ]; then
    . "$MODDIR/core/operation-lock.sh" || exit 1
    omni_lock_acquire || {
        echo '{"ok":false,"error":"已有字体挂载事务正在执行，本次挂载未启动"}'
        exit 1
    }
    trap 'omni_lock_release' EXIT HUP INT TERM
fi

mkdir -p "$TXNDIR" 2>/dev/null

# 当前配置摘要（决定是否需要重做）
cur=$(cat "$CONFDIR/current" 2>/dev/null | tr -d '\r\n')
cjk=$(cat "$CONFDIR/cjk" 2>/dev/null | tr -d '\r\n')
latin=$(cat "$CONFDIR/latin" 2>/dev/null | tr -d '\r\n')
if [ -z "$cur$cjk$latin" ]; then
    printf '{"ok":true,"backend":"none","applied":0,"reason":"无配置"}\n'
    exit 0
fi

# Fail closed before writing a transaction or touching any mount backend.
preflight=$(MODDIR="$MODDIR" sh "$MODDIR/core/preflight.sh" 2>/dev/null)
if [ "$?" -ne 0 ]; then
    _log error "字体应用预检失败: $preflight"
    printf '{"ok":false,"backend":"preflight","error":%s}\n' "$(sh "$MODDIR/core/jstr.sh" "$preflight")"
    exit 1
fi

backend=$(_detect_backend)
# K100PM's current runtime/XML map and font compatibility are not fully
# validated. Reject before creating
# current.txn or touching any mount backend.
if [ "$backend" = "xiaomi_runtime_overlay" ]; then
    out=$(sh "$MODDIR/core/xiaomi/apply.sh" apply 2>/dev/null)
    _log warn "K100PM 字体写入被安全门禁阻止: $out"
    printf '%s\n' "$out"
    exit 1
fi
txn="txn-$(date '+%s')-$"

# 事务记录
printf 'txn=%s\nbackend=%s\nconfig=%s/%s/%s\ntime=%s\nphase=started\n' \
    "$txn" "$backend" "$cur" "$cjk" "$latin" "$(date '+%Y-%m-%d %H:%M:%S')" \
    > "$TXNDIR/current.txn" 2>/dev/null

_log info "挂载开始 txn=$txn backend=$backend"

case "$backend" in
    xiaomi_runtime_overlay)
        out=$(sh "$MODDIR/core/xiaomi/apply.sh" apply 2>/dev/null)
        case "$out" in
            *'"ok":true'*) ;;
            *)
                _log error "Xiaomi Runtime Overlay 失败: $out"
                printf '{"ok":false,"txn":"%s","backend":"xiaomi_runtime_overlay","error":%s}\n' "$txn" \
                    "$(sh "$MODDIR/core/jstr.sh" "$out")"
                exit 1
                ;;
        esac
        ;;
    theme_copy)
        # Legacy single-file theme route for other MIUI/HyperOS profiles.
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
case "$backend" in
    magic_mount|xiaomi_runtime_overlay) verr=$(sh "$MT/backend/magic_mount.sh" verify-payload 2>/dev/null) ;;
    *) verr=$(sh "$MT/backend/$backend.sh" verify 2>/dev/null) ;;
esac
case "$verr" in
    *'"ok":true'*) ;;
    *)
        _log error "验证失败: $verr，开始回滚"
        case "$backend" in
            xiaomi_runtime_overlay) rb=$(sh "$MODDIR/core/xiaomi/apply.sh" restore 2>/dev/null) ;;
            magic_mount) rb=$(sh "$MT/backend/magic_mount.sh" rollback 2>/dev/null) ;;
            *) rb=$(sh "$MT/backend/$backend.sh" rollback 2>/dev/null) ;;
        esac
        case "$rb" in
            *'"ok":true'*) rb_state="restored" ;;
            *) rb_state="restore-failed"; _log error "回滚未确认成功: $rb" ;;
        esac
        printf '{"ok":false,"txn":"%s","backend":"%s","error":"验证失败","rollback":"%s","detail":%s,"rollbackDetail":%s}\n' \
            "$txn" "$backend" "$rb_state" "$(sh "$MODDIR/core/jstr.sh" "$verr")" "$(sh "$MODDIR/core/jstr.sh" "$rb")"
        exit 1
        ;;
esac

# 提交
sed 's/^phase=.*/phase=committed/' "$TXNDIR/current.txn" > "$TXNDIR/.t" 2>/dev/null && \
    mv -f "$TXNDIR/.t" "$TXNDIR/current.txn" 2>/dev/null

_log info "挂载完成 txn=$txn backend=$backend"
printf '{"ok":true,"txn":"%s","backend":"%s","verify":%s}\n' "$txn" "$backend" "$verr"
