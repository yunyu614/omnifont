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

_systemui_pid() {
    if command -v pidof >/dev/null 2>&1; then
        pidof com.android.systemui 2>/dev/null | awk '{print $1}'
    else
        ps -A 2>/dev/null | awk '$NF=="com.android.systemui" {print $2; exit}'
    fi
}
_systemui_alive() {
    [ -n "$(_systemui_pid)" ]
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
    # 只移除空的模块 overlay 目录；不递归删除未登记或被外部修改的文件。
    if [ ! -f "$CONFDIR/manual" ]; then
        for p in system system_ext product vendor odm; do
            case "$p" in
                system) d="$MODDIR/system/fonts" ;;
                *) d="$MODDIR/system/$p/fonts" ;;
            esac
            [ -d "$d" ] && rmdir "$d" 2>/dev/null
            [ "$p" = "system" ] || { parent="$MODDIR/system/$p"; [ -d "$parent" ] && rmdir "$parent" 2>/dev/null; }
        done
        [ -d "$MODDIR/system" ] && rmdir "$MODDIR/system" 2>/dev/null
    fi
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

# 延迟确认：检查 SystemUI 是否稳定，以及真实系统路径是否仍为目标字体。
# dmesg ring buffer 行数不稳定，AVC 只作为诊断证据，不单独触发回滚。
_late_check() {
    [ -f "$STATE" ] || return 0
    ph=$(sed -n 's/^phase=//p' "$STATE" 2>/dev/null)
    [ "$ph" = "committed" ] || return 0
    probe_event "boot-guard-late-check-start" "phase=$ph"

    bad=0
    reason=""
    pid1=$(_systemui_pid)
    sleep 3
    pid2=$(_systemui_pid)
    sleep 3
    pid3=$(_systemui_pid)
    if [ -z "$pid1" ] || [ -z "$pid2" ] || [ -z "$pid3" ]; then
        bad=1; reason="SystemUI 进程未持续运行"
    elif [ "$pid1" != "$pid2" ] && [ "$pid2" != "$pid3" ]; then
        bad=1; reason="SystemUI 疑似持续崩溃重启"
    fi

    if [ "$bad" = "0" ]; then
        if [ -f "$CONFDIR/manual" ]; then
            manual_total=0
            for f in "$MODDIR/system/fonts"/*.ttf "$MODDIR/system/fonts"/*.otf "$MODDIR/system/fonts"/*.ttc; do
                [ -e "$f" ] || [ -L "$f" ] || continue
                manual_total=$((manual_total + 1))
                base=$(basename "$f" 2>/dev/null)
                if [ ! -f "/system/fonts/$base" ] || ! cmp -s "$f" "/system/fonts/$base" 2>/dev/null; then
                    bad=1; reason="手动字体覆盖与系统实际文件不一致:$base"; break
                fi
            done
            [ "$manual_total" -gt 0 ] || { bad=1; reason="手动字体覆盖目录为空"; }
        elif [ -f "$CONFDIR/mount-txn" ]; then
            LIVE=$(sh "$MODDIR/mount/backend/magic_mount.sh" verify 2>/dev/null)
            case "$LIVE" in *'"ok":true'*) ;; *) bad=1; reason="系统实际字体挂载校验失败"; printf '%s\n' "$LIVE" >> "$LOG" 2>/dev/null ;; esac
        elif [ -f /data/system/theme/fonts/Roboto-Regular.ttf ]; then
            LIVE=$(sh "$MODDIR/mount/backend/theme_copy.sh" verify 2>/dev/null)
            case "$LIVE" in *'"ok":true'*) ;; *) bad=1; reason="主题字体实际文件校验失败"; printf '%s\n' "$LIVE" >> "$LOG" 2>/dev/null ;; esac
        fi
    fi

    if command -v logcat >/dev/null 2>&1; then
        AVC=$(logcat -b all -d -t 500 2>/dev/null | grep -i 'avc:.*denied' | grep -iE 'font|theme_webview|system_theme|/system.*/fonts' | tail -5)
        if [ -n "$AVC" ]; then
            printf '%s\n' "$AVC" >> "$LOG" 2>/dev/null
            probe_event "boot-guard-avc-observed" "检查日志已记录；以真实路径校验结果决定是否回滚"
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
        while [ $i -lt 600 ]; do
            [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] && _systemui_alive && break
            sleep 2
            i=$((i + 1))
        done
        if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] && _systemui_alive; then
            _set_phase committed
            rm -f "$CONFDIR/booting" 2>/dev/null
            echo "$(date '+%s')" > "$CONFDIR/boot-ok" 2>/dev/null
            _systemui_pid > "$CONFDIR/systemui-pid" 2>/dev/null
            rm -f "$CONFDIR/dmesg-mark" 2>/dev/null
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
        if ! . "$MODDIR/core/xiaomi/legacy-boot-gate.sh" 2>/dev/null || ! ofx_legacy_boot_allowed; then
            printf '%s\n' '{"ok":false,"code":"LEGACY_RESTORE_LOCKED","error":"通用强制回滚不可用；请使用小米专用诊断与恢复入口。"}'
            exit 1
        fi
        _rollback "手动触发"
        ;;

    *)
        echo "用法: boot-guard.sh start|verify|commit|check|late-check|force-rollback"
        ;;
esac
