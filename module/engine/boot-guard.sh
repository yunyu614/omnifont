#!/system/bin/sh
# OmniFont - 开机守卫
#
# 用法：sh boot-guard.sh start|verify|commit|check|force-rollback
#
# 生命周期：
#   post-fs-data : start  记录 boot_id，写 phase=booting
#   post-mount   : verify 校验挂载结果，写 phase=mounted
#   service      : commit 等开机完成 + SystemUI 存活 → phase=committed
#   下次 post-fs-data: check 发现 phase != committed → 回滚
#
# 回滚动作：
#   清 $MODDIR/system/fonts
#   恢复 theme_webview 原始指向
#   current → current.disabled
#   保留 fonts/ 用户字体库

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}
CONFDIR="$MODDIR/config"
FONTS="$MODDIR/fonts"
LOG="$MODDIR/omnifont.log"
STATE="$CONFDIR/boot-state"
OFV4_PROBE_GUARD_STATE_PATH="$STATE"
export OFV4_PROBE_GUARD_STATE_PATH
. "$MODDIR/core/v4/boot-probe.sh" 2>/dev/null
probe_event() { ofv4_probe_record "$1" "${2:-}"; }
log() { echo "[$(date '+%m-%d %H:%M')] $*" >> "$LOG" 2>/dev/null; }

# 不用 sed -i：部分 Android 的 sed/busybox 不支持就地编辑，改为 awk 重写 + 原子替换
_set_phase() {
    ph="$1"
    [ -f "$STATE" ] || return 0
    awk -v p="$ph" '
        BEGIN { done = 0 }
        /^phase=/ { print "phase=" p; done = 1; next }
        { print }
        END { if (!done) print "phase=" p }
    ' "$STATE" 2>/dev/null > "$STATE.tmp" && mv -f "$STATE.tmp" "$STATE" 2>/dev/null
    rm -f "$STATE.tmp" 2>/dev/null
    probe_event "boot-guard-phase-$ph"
}

_boot_id() {
    cat /proc/sys/kernel/random/boot_id 2>/dev/null || \
    getprop ro.boottime.init 2>/dev/null || \
    date '+%s'
}

_systemui_alive() {
    # ps 输出里找 com.android.systemui 进程
    ps -A 2>/dev/null | grep -q 'com.android.systemui' && return 0
    ps 2>/dev/null | grep -q 'com.android.systemui' && return 0
    return 1
}

_cfg_hash() {
    { cat "$CONFDIR/current" "$CONFDIR/cjk" "$CONFDIR/latin" 2>/dev/null; } \
        | md5sum 2>/dev/null | cut -d' ' -f1
}

_rollback() {
    probe_event "boot-guard-rollback" "$1"
    log "回滚：$1"
    # magic_mount 的槽位可能分布在 system_ext/product/vendor 等分区。
    # 先按事务清除本模块登记的软链，再清理 system 下的手动覆盖文件。
    MR=$(sh "$MODDIR/mount/backend/magic_mount.sh" rollback 2>/dev/null)
    log "magic_mount rollback: ${MR:-no-output}"
    SR=$(sh "$MODDIR/mount/backend/standalone_bind.sh" rollback 2>/dev/null)
    log "standalone rollback: ${SR:-no-output}"
    rm -rf "$MODDIR/system" 2>/dev/null
    # theme 链恢复
    if [ -f "$CONFDIR/webview-orig" ]; then
        ORIG=$(cat "$CONFDIR/webview-orig" 2>/dev/null)
        [ -n "$ORIG" ] && { rm -f /data/system/fonts/theme_webview/Roboto-Regular.ttf 2>/dev/null; \
                            ln -sf "$ORIG" /data/system/fonts/theme_webview/Roboto-Regular.ttf 2>/dev/null; }
    fi
    # 统一走 theme_copy 的恢复接口，不再自己硬删主题字体
    sh "$MODDIR/mount/backend/theme_copy.sh" rollback 2>/dev/null >/dev/null
    [ -f "$CONFDIR/current" ] && mv -f "$CONFDIR/current" "$CONFDIR/current.disabled" 2>/dev/null
    rm -f "$CONFDIR/cjk" "$CONFDIR/latin" "$CONFDIR/booting" "$CONFDIR/applied" "$CONFDIR/font.md5" 2>/dev/null
    rm -f "$STATE" 2>/dev/null
}

# 延迟确认：开机完成后 60s 再验一次，专抓运行期才暴露的问题
#   - SystemUI 是否还活着（字体导致崩溃会在这里体现）
#   - dmesg 里有没有与本模块相关的 AVC 拒绝（SELinux 拦了字体读取）
_late_check() {
    [ -f "$STATE" ] || return 0
    ph=$(sed -n 's/^phase=//p' "$STATE" 2>/dev/null)
    [ "$ph" = "committed" ] || return 0
    probe_event "boot-guard-late-check-start" "phase=$ph"

    bad=0
    reason=""

    if ! _systemui_alive; then
        bad=1; reason="SystemUI 不在运行"
    fi

    # AVC：只看本次 commit 之后新增的日志，避免历史记录误触发
    if [ "$bad" = "0" ] && command -v dmesg >/dev/null 2>&1; then
        MARK=0
        [ -f "$CONFDIR/dmesg-mark" ] && MARK=$(cat "$CONFDIR/dmesg-mark" 2>/dev/null || echo 0)
        AVC=$(dmesg 2>/dev/null | tail -n +$((MARK + 1)) \
              | grep -i 'avc:.*denied' \
              | grep -iE 'font|theme_webview|system_theme' | tail -5)
        if [ -n "$AVC" ]; then
            bad=1; reason="SELinux 拒绝字体访问"
            printf '%s\n' "$AVC" >> "$LOG" 2>/dev/null
        fi
    fi

    if [ "$bad" = "1" ]; then
        log "late-check 失败: $reason"
        printf '%s\n' "$reason" > "$CONFDIR/late-failed" 2>/dev/null
        probe_event "boot-guard-late-check-failed" "$reason"
        _rollback "late-check: $reason"
    else
        probe_event "boot-guard-late-check-passed"
        log "late-check 通过"
        rm -f "$CONFDIR/late-failed" 2>/dev/null
    fi
}

case "$1" in
    start)
        mkdir -p "$CONFDIR" 2>/dev/null
        # 有配置才需要守卫
        [ -f "$CONFDIR/current" ] || [ -f "$CONFDIR/cjk" ] || [ -f "$CONFDIR/latin" ] || exit 0
        # late-load 模式：系统已经起来才加载模块，不能写 booting
        # （否则下次正常开机会误判为「上次未完成」而回滚）
        MODE=$(sh "$MODDIR/engine/detector.sh" boot-mode 2>/dev/null)
        if [ "$MODE" = "late-load" ]; then
            log "late-load 模式，跳过 booting 标记"
            exit 0
        fi
        printf 'phase=booting\nboot_id=%s\nconfig_hash=%s\ntime=%s\n' \
            "$(_boot_id)" "$(_cfg_hash)" "$(date '+%s')" > "$STATE" 2>/dev/null
        rm -f "$CONFDIR/late-failed" 2>/dev/null
        log "guard start boot_id=$(_boot_id)"
        probe_event "boot-guard-start" "boot_id=$(_boot_id)"
        ;;

    verify)
        [ -f "$STATE" ] || exit 0

        # 【关键】初始必须是失败。旧实现 ok=1，空挂载也会通过。
        ok=0
        detail=""

        # 0) HyperOS manual 模式：直接验证 /system/fonts 中的真文件是否与模块文件逐字节一致。
        # 该模式没有 mount-txn，也不走 theme_copy；必须在这里完成 verify，才能允许 service commit。
        if [ -f "$CONFDIR/manual" ]; then
            manual_total=0
            manual_bad=0
            for f in "$MODDIR/system/fonts"/*.ttf "$MODDIR/system/fonts"/*.otf "$MODDIR/system/fonts"/*.ttc; do
                [ -e "$f" ] || [ -L "$f" ] || continue
                manual_total=$((manual_total + 1))
                base=$(basename "$f")
                sys="/system/fonts/$base"
                if [ -f "$sys" ] && cmp -s "$f" "$sys" 2>/dev/null; then
                    :
                else
                    manual_bad=$((manual_bad + 1))
                    detail="manual-mismatch:$base"
                fi
            done
            if [ "$manual_total" -gt 0 ] && [ "$manual_bad" -eq 0 ]; then
                ok=1
                detail="manual:$manual_total"
            fi
        fi

        # 1) 有 magic mount 事务记录 → 交给后端做真实校验
        if [ "$ok" = "0" ] && [ -f "$CONFDIR/mount-txn" ]; then
            R=$(sh "$MODDIR/mount/backend/magic_mount.sh" verify 2>/dev/null)
            case "$R" in
                *'"ok":true'*) ok=1; detail="magic_mount:$R" ;;
                *) detail="magic_mount:$R" ;;
            esac
        fi

        # 2) theme_copy：检查真实目标文件 + webview 链 + 内容一致性
        if [ "$ok" = "0" ] && [ ! -f "$CONFDIR/manual" ] && [ -f /data/system/theme/fonts/Roboto-Regular.ttf ]; then
            R=$(sh "$MODDIR/mount/backend/theme_copy.sh" verify 2>/dev/null)
            case "$R" in
                *'"ok":true'*) ok=1; detail="theme_copy:$R" ;;
                *) detail="theme_copy:$R" ;;
            esac
        fi

        # 3) 两种都没成功 → 明确失败，不伪造 mounted
        if [ "$ok" = "1" ]; then
            _set_phase mounted
            log "guard verify ok $detail"
            probe_event "boot-guard-verify-passed" "$detail"
        else
            log "guard verify failed $detail"
            probe_event "boot-guard-verify-failed" "$detail"
            _rollback "verify 失败：无有效挂载"
        fi
        ;;

    commit)
        [ -f "$STATE" ] || exit 0
        # 强制门禁：没经过 verify 的事务不允许提交
        ph=$(sed -n 's/^phase=//p' "$STATE" 2>/dev/null)
        case "$ph" in
            committed) exit 0 ;;
            mounted) ;;
            *)
                log "commit 拒绝：phase=$ph（未通过 verify，或后端无 post-mount）"
                probe_event "boot-guard-commit-rejected" "phase=$ph"
                printf '{"ok":false,"phase":"%s","error":"未通过 verify，不可提交"}\n' "$ph"
                exit 0
                ;;
        esac
        # 测试环境可跳过等待（容器里没有 boot_completed 和 SystemUI）
        if [ "$OMNI_SKIP_WAIT" = "1" ]; then
            _set_phase committed
            log "guard commit（跳过等待，测试模式）"
            probe_event "boot-guard-commit-test-mode"
            exit 0
        fi
        i=0
        while [ $i -lt 90 ]; do
            [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] && _systemui_alive && break
            sleep 2
            i=$((i + 1))
        done
        if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] && _systemui_alive; then
            _set_phase committed
            rm -f "$CONFDIR/booting" 2>/dev/null
            echo "$(date '+%s')" > "$CONFDIR/boot-ok" 2>/dev/null
            dmesg 2>/dev/null | wc -l > "$CONFDIR/dmesg-mark" 2>/dev/null
            log "guard commit ok"
            probe_event "boot-guard-commit-passed"
            # 延迟确认：60 秒后再验一次（独立进程，避免父 shell 退出后被杀）
            ( sleep 60; sh "$MODDIR/engine/boot-guard.sh" late-check ) >/dev/null 2>&1 &
        else
            log "guard commit failed: bootanim/SystemUI 异常"
            probe_event "boot-guard-commit-timeout" "boot_completed_or_systemui_not_ready"
        fi
        ;;

    check)
        # 上次没提交 → 回滚
        if [ -f "$STATE" ]; then
            ph=$(sed -n 's/^phase=//p' "$STATE" 2>/dev/null)
            if [ "$ph" != "committed" ]; then
                _rollback "上次开机未提交 (phase=$ph)"
            fi
        fi
        # 老版本 booting 兼容
        if [ -f "$CONFDIR/booting" ]; then
            _rollback "旧 booting 标记残留"
        fi
        ;;

    late-check)
        _late_check
        ;;

    force-rollback)
        _rollback "手动触发"
        ;;

    *)
        echo "用法: boot-guard.sh start|verify|commit|check|late-check|force-rollback"
        ;;
esac
