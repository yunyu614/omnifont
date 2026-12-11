#!/system/bin/sh
# OmniFont - 统一命令分发
# 用法: sh bin/omni.sh <command> [args...]
#
# 命令：status fonts slots apply restore font-del inspect size
#       ttc-split ttc-pack set-weight update-check update-install
#       hook-status log log-clear

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
. "$MODDIR/bin/paths.sh" 2>/dev/null
FONTS="$FONTS"
CONF="$CONFDIR/current"
LOG="$LOG"

. "$MODDIR/bin/lib-sfnt.sh"

esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/\\t/g'; }
# JSON 字符串统一走 core/jstr.sh（唯一转义实现）
jstr() {
    sh "$MODDIR/core/jstr.sh" "$1"
}

_validate_font_file() {
    vf="$1"
    [ -s "$vf" ] || { echo '{"ok":false,"error":"字体文件为空"}'; return 1; }
    # Validate every SFNT directory and table bound first; for TTC also return
    # per-face metadata only after the container-wide validation succeeds.
    if is_ttc "$vf"; then
        sh "$MODDIR/font/engine.sh" validate "$vf" >/dev/null 2>&1 || {
            echo '{"ok":false,"error":"TTC 容器或面结构校验失败"}'; return 1;
        }
        sh "$MODDIR/font/engine.sh" faces "$vf" 2>/dev/null
    else
        sh "$MODDIR/font/engine.sh" validate "$vf" 2>/dev/null
    fi
}

# K100PM（songyuan / M098FE）走已实机验证的主题字体精确替换后端。
_is_k100pm() {
    . "$MODDIR/core/xiaomi/legacy-boot-gate.sh" 2>/dev/null || return 1
    ofx_is_k100pm "$(getprop ro.product.device 2>/dev/null)" "$(getprop ro.product.model 2>/dev/null)"
}
_theme_exact() { exec sh "$MODDIR/mount/backend/theme_exact.sh" "$@"; }

CMD="$1"
shift 2>/dev/null

# Serialize state-changing commands. Repeated taps fail fast instead of racing
# over current/cjk/latin files or mounting the same transaction concurrently.
case "$CMD" in
    apply|rollback|restore|force-rollback|set-level|clear-split|font-del|import-out|xiaomi-apply|xiaomi-restore|xiaomi-theme)
        . "$MODDIR/core/operation-lock.sh" || exit 1
        omni_lock_acquire || {
            echo '{"ok":false,"error":"已有字体应用、回退或恢复任务正在执行，请稍后再试"}'
            exit 1
        }
        export OMNI_LOCK_HELD=1
        trap 'omni_lock_release' EXIT HUP INT TERM
        ;;
esac

case "$CMD" in

# ---------- 运行时字体配置（只读诊断）----------
xiaomi-profile)
    exec sh "$MODDIR/core/xiaomi/profile.sh" report
    ;;
xiaomi-plan)
    exec sh "$MODDIR/core/xiaomi/profile.sh" plan
    ;;
xiaomi-mount-visibility)
    exec sh "$MODDIR/core/xiaomi/mount-visibility.sh"
    ;;
xiaomi-runtime-snapshot)
    exec sh "$MODDIR/core/xiaomi/runtime-snapshot.sh"
    ;;
xiaomi-apply)
    sh "$MODDIR/core/xiaomi/apply.sh" apply
    exit $?
    ;;
xiaomi-restore)
    sh "$MODDIR/core/xiaomi/apply.sh" restore
    exit $?
    ;;
# 主题字体精确替换（K100PM 认证路径）：capture/certify/status/apply/adopt/rollback/verify
xiaomi-theme)
    sh "$MODDIR/mount/backend/theme_exact.sh" "$@"
    exit $?
    ;;
profile-bundle)
    exec sh "$MODDIR/core/v4/cli.sh" profile-bundle
    ;;
runtime-font-config)
    exec sh "$MODDIR/core/v4/cli.sh" runtime-font-config
    ;;
boot-probe-enable)
    exec sh "$MODDIR/core/v4/cli.sh" probe-enable
    ;;
boot-probe-disable)
    exec sh "$MODDIR/core/v4/cli.sh" probe-disable
    ;;
boot-probe-status)
    exec sh "$MODDIR/core/v4/cli.sh" probe-status
    ;;
boot-probe-report)
    exec sh "$MODDIR/core/v4/cli.sh" probe-report-json
    ;;
boot-probe-clear)
    exec sh "$MODDIR/core/v4/cli.sh" probe-clear
    ;;

# ---------- 首页聚合状态（单次 Root bridge 调用）----------
home)
    HOME_STATUS=$(sh "$MODDIR/bin/status.sh" 2>/dev/null)
    HOME_FONTS=$(sh "$MODDIR/bin/omni.sh" fonts 2>/dev/null)
    case "$HOME_STATUS" in *'"ok":true'*) ;; *) echo '{"ok":false,"error":"首页状态读取失败"}'; exit 1 ;; esac
    case "$HOME_FONTS" in *'"ok":true'*) ;; *) echo '{"ok":false,"error":"字体库读取失败"}'; exit 1 ;; esac
    printf '{"ok":true,"status":%s,"fonts":%s}\n' "$HOME_STATUS" "$HOME_FONTS"
    ;;

# ---------- 状态 ----------
status)
    sh "$MODDIR/bin/status.sh"
    ;;
task-start|task-status|task-cancel)
    ACTION=${CMD#task-}
    exec sh "$MODDIR/bin/task.sh" "$ACTION" "$@"
    ;;

# ---------- 字体列表 ----------
fonts)
    CUR=""
    [ -f "$CONF" ] && CUR=$(cat "$CONF" 2>/dev/null | tr -d '\r\n')
    HISTORY="$CONFDIR/history"

    printf '{"ok":true,"list":['
    FIRST=1
    emit() {
        f="$1"; n=$(basename "$f")
        s=$(stat -c %s "$f" 2>/dev/null || echo 0)
        [ $FIRST -eq 1 ] || printf ','
        if [ "$n" = "$CUR" ]; then a=true; else a=false; fi
        printf '{"name":%s,"size":%s,"active":%s}' "$(jstr "$n")" "$s" "$a"
        FIRST=0
    }

    # 1. 历史按行读取，支持中文和空格文件名。
    if [ -f "$HISTORY" ]; then
        while IFS= read -r n; do
            [ -f "$FONTS/$n" ] && emit "$FONTS/$n"
        done < "$HISTORY"
    fi
    # 2. 其余字体按体积降序读取；不使用命令替换拆分文件名。
    FONT_LIST="$MODDIR/tmp/fonts.$$"
    mkdir -p "$MODDIR/tmp" 2>/dev/null
    chmod 0700 "$MODDIR/tmp" 2>/dev/null
    ls -1 -S "$FONTS" 2>/dev/null > "$FONT_LIST"
    while IFS= read -r n; do
        case "$n" in *.ttf|*.TTF|*.otf|*.OTF|*.ttc|*.TTC) ;; *) continue ;; esac
        if [ -f "$HISTORY" ] && grep -F -x -e "$n" "$HISTORY" >/dev/null 2>&1; then continue; fi
        [ -f "$FONTS/$n" ] && emit "$FONTS/$n"
    done < "$FONT_LIST"
    rm -f "$FONT_LIST" 2>/dev/null
    printf ']}\n'
    ;;

# ---------- 槽位 ----------
slots)
    sh "$MODDIR/bin/slots.sh"
    ;;
scan)
    sh "$MODDIR/engine/scanner.sh"
    ;;
classify)
    sh "$MODDIR/engine/classifier.sh"
    ;;
plan)
    sh "$MODDIR/engine/planner.sh"
    ;;
doctor)
    echo "--- environment ---"
    sh "$MODDIR/engine/detector.sh" json
    echo "--- adapter ---"
    sh "$MODDIR/engine/adapter.sh" json
    echo "--- boot-guard ---"
    [ -f "$MODDIR/config/boot-state" ] && cat "$MODDIR/config/boot-state" || echo "no boot-state"
    echo "--- plan ---"
    sh "$MODDIR/engine/planner.sh" 2>/dev/null | head -c 600
    echo
    ;;
force-rollback)
    sh "$MODDIR/engine/boot-guard.sh" force-rollback
    ;;

# ---------- 槽位明细（分类 + 计划 + 生效状态）----------
slots-detail)
    mkdir -p "$MODDIR/config" 2>/dev/null
    SLOT_CACHE="$MODDIR/config/slots-detail.json"
    SLOT_CACHE_KEY="$MODDIR/config/slots-detail.key"
    SLOT_LOCK="$MODDIR/config/.slots-detail.lock"
    if [ "$1" = "force" ]; then
        rm -f "$SLOT_CACHE" "$SLOT_CACHE_KEY" 2>/dev/null
    fi
    BOOT_ID=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
    [ -n "$BOOT_ID" ] || BOOT_ID=$(getprop ro.boot.bootreason 2>/dev/null)
    TXN_KEY=$(cat "$MODDIR/config/mount-txn" "$MODDIR/backup/theme-orig/applied.sha256" 2>/dev/null | md5sum | awk '{print $1}')
    SLOT_KEY=$({ printf '%s\n' "$BOOT_ID" "$TXN_KEY"; getprop ro.build.fingerprint 2>/dev/null; sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -1; for k in current cjk latin level; do printf '%s=' "$k"; cat "$MODDIR/config/$k" 2>/dev/null; done; } | md5sum | awk '{print $1}')
    if [ -s "$SLOT_CACHE" ] && [ -f "$SLOT_CACHE_KEY" ] && [ "$(cat "$SLOT_CACHE_KEY" 2>/dev/null)" = "$SLOT_KEY" ]; then
        cat "$SLOT_CACHE"
        exit 0
    fi
    if [ -d "$SLOT_LOCK" ]; then
        SLOT_PID=$(cat "$SLOT_LOCK/pid" 2>/dev/null)
        SLOT_STARTED=$(cat "$SLOT_LOCK/started" 2>/dev/null)
        SLOT_NOW_TS=$(date +%s 2>/dev/null)
        case "$SLOT_STARTED:$SLOT_NOW_TS" in *[!0-9:]*|:*) SLOT_AGE=999999 ;; *) SLOT_AGE=$((SLOT_NOW_TS - SLOT_STARTED)) ;; esac
        if [ -n "$SLOT_PID" ] && kill -0 "$SLOT_PID" 2>/dev/null && [ "$SLOT_AGE" -lt 150 ] 2>/dev/null; then
            echo '{"ok":true,"loading":true}'
            exit 0
        fi
        # 进程已退出或超过 150 秒无结果：清理僵尸锁，允许重试。
        [ -n "$SLOT_PID" ] && kill "$SLOT_PID" 2>/dev/null
        rm -rf "$SLOT_LOCK" 2>/dev/null
    fi
    if mkdir "$SLOT_LOCK" 2>/dev/null; then
        printf '%s' "$SLOT_KEY" > "$SLOT_LOCK/key"
        date +%s > "$SLOT_LOCK/started"
        nohup sh "$MODDIR/bin/omni.sh" slots-build "$SLOT_KEY" >/dev/null 2>&1 </dev/null &
        echo "$!" > "$SLOT_LOCK/pid"
    fi
    echo '{"ok":true,"loading":true}'
    ;;
slots-build)
    WORK_KEY="$1"
    SLOT_LOCK="$MODDIR/config/.slots-detail.lock"
    SLOT_CACHE="$MODDIR/config/slots-detail.json"
    SLOT_CACHE_KEY="$MODDIR/config/slots-detail.key"
    SLOT_TMP="$MODDIR/config/.slots-detail.$$"
    [ -n "$WORK_KEY" ] && [ -d "$SLOT_LOCK" ] && [ "$(cat "$SLOT_LOCK/key" 2>/dev/null)" = "$WORK_KEY" ] || exit 1
    slot_cleanup() {
        rm -f "$SLOT_TMP" "$MODDIR/config/.slot-class.$" "$MODDIR/config/.slot-plan.$" "$MODDIR/config/.slot-gen.$" 2>/dev/null
        [ "$(cat "$SLOT_LOCK/key" 2>/dev/null)" = "$WORK_KEY" ] && rm -rf "$SLOT_LOCK" 2>/dev/null
    }
    trap 'slot_cleanup' EXIT HUP INT TERM

    CLASS_FILE="$MODDIR/config/.slot-class.$$"
    PLAN_FILE="$MODDIR/config/.slot-plan.$$"
    GEN_FILE="$MODDIR/config/.slot-gen.$$"
    sh "$MODDIR/engine/classifier.sh" tsv > "$CLASS_FILE" 2>/dev/null
    CLASS_RC=$?
    if [ "$CLASS_RC" -eq 0 ] && [ ! -s "$CLASS_FILE" ]; then CLASS_RC=1; fi
    sh "$MODDIR/engine/planner.sh" tsv > "$PLAN_FILE" 2>/dev/null
    PLAN_RC=$?
    : > "$GEN_FILE"

    # HyperOS/MIUI 使用主题字体单入口：以真实后端 verify 作为生效证据，
    # 不再把主题目标误判为普通 system/fonts 软链。
    ROM_NOW=$(sh "$MODDIR/engine/detector.sh" rom 2>/dev/null)
    if [ "$ROM_NOW" = "HyperOS" ] || [ "$ROM_NOW" = "MIUI" ]; then
        # Xiaomi runtime overlay is a separate three-target backend. Do not
        # collapse its evidence into the legacy theme-copy Roboto-only check.
        XIAOMI_STATE="$MODDIR/config/xiaomi-runtime-overlay.state"
        if [ -f "$XIAOMI_STATE" ]; then
            TXN_OK=0
            awk -F '\\t' '
                NF >= 4 {
                    n++
                    if (!(($1 == "system") && ($2 == "Roboto-Regular.ttf" || $2 == "MiSansL3.otf" || $2 == "NotoSansCJK-Regular.ttc"))) bad=1
                }
                END { exit !(n == 3 && !bad) }
            ' "$MODDIR/config/mount-txn" 2>/dev/null && TXN_OK=1
            for spec in \
                "Roboto-Regular.ttf:latin" \
                "MiSansL3.otf:cjk" \
                "NotoSansCJK-Regular.ttc:ttc"; do
                slot=${spec%%:*}
                kind=${spec#*:}
                module_file="$MODDIR/system/fonts/$slot"
                system_file="/system/fonts/$slot"
                state_key="hash_$kind"
                expected=$(sed -n "s/^$state_key=//p" "$XIAOMI_STATE" 2>/dev/null | head -1)
                actual=$(cksum "$module_file" 2>/dev/null | awk '{print $1 ":" $2}')
                if [ "$TXN_OK" = "1" ] && [ -s "$module_file" ] && [ -s "$system_file" ] && [ "$expected" = "$actual" ] && cmp -s "$module_file" "$system_file" 2>/dev/null; then
                    case "$kind" in
                        latin) source=$(sed -n 's/^latin=//p' "$XIAOMI_STATE" | head -1) ;;
                        cjk) source=$(sed -n 's/^cjk=//p' "$XIAOMI_STATE" | head -1) ;;
                        ttc) source="中文 TTC（face 2/3）" ;;
                    esac
                    printf 'system\\t%s\\tactive\\t%s\\n' "$slot" "$source" >> "$GEN_FILE"
                elif [ -f "$XIAOMI_STATE" ]; then
                    printf 'system\\t%s\\tbroken\\txiaomi-runtime-overlay\\n' "$slot" >> "$GEN_FILE"
                fi
            done
        elif grep -q '^Roboto-Regular.ttf' "$PLAN_FILE" 2>/dev/null; then
            TV=$(sh "$MODDIR/mount/backend/theme_copy.sh" verify 2>/dev/null)
            case "$TV" in
                *'"ok":true'*) printf 'system\\tRoboto-Regular.ttf\\tactive\\ttheme-copy\\n' >> "$GEN_FILE" ;;
                *)
                    if [ -n "$(cat "$MODDIR/config/current" "$MODDIR/config/cjk" "$MODDIR/config/latin" 2>/dev/null)" ]; then
                        printf 'system\\tRoboto-Regular.ttf\\tbroken\\ttheme-copy\\n' >> "$GEN_FILE"
                    fi
                    ;;
            esac
        fi
    else
        PARTS="system system_ext product vendor odm my_product my_stock mi_ext"
        for part in $PARTS; do
            GEN="$MODDIR/$part/fonts"
            SYSDIR="/$part/fonts"
            for f in "$GEN"/*.ttf "$GEN"/*.otf "$GEN"/*.ttc; do
                [ -e "$f" ] || [ -L "$f" ] || continue
                base=$(basename "$f")
                sys="$SYSDIR/$base"
                [ -f "$sys" ] || continue
                src="$f"
                [ -L "$src" ] && src=$(readlink -f "$src" 2>/dev/null)
                [ -n "$src" ] && [ -f "$src" ] || continue
                if cmp -s "$src" "$sys" 2>/dev/null; then
                    printf '%s\t%s\tactive\t%s\n' "$part" "$base" "$src" >> "$GEN_FILE"
                fi
            done
        done
    fi

    if [ "$CLASS_RC" -ne 0 ] || [ "$PLAN_RC" -ne 0 ]; then
        printf '{"ok":false,"error":"槽位分类或替换计划生成失败，状态无法确认","slots":[]}' > "$SLOT_TMP"
    else
        awk -F '\t' -v planfile="$PLAN_FILE" -v genpath="$GEN_FILE" '
        BEGIN {
            while ((getline line < planfile) > 0) {
                n = split(line, p, "\t")
                if (n >= 3 && p[1] != "" && p[2] != "") {
                    part = p[3]
                    if (part == "theme") part = "system"
                    plan[part "/" p[1]] = p[2]
                }
            }
            close(planfile)
            while ((getline line < genpath) > 0) {
                split(line, g, "\t")
                if (g[1] != "" && g[2] != "") { gen[g[1] "/" g[2]] = g[3]; gen_src[g[1] "/" g[2]] = g[4] }
            }
            close(genpath)
            first = 1
            printf "{\"ok\":true,\"slots\":["
        }
        {
            name = $1
            if (name == "") next
            part = $2
            size = $3; role = $4; risk = $5
            key = part "/" name
            rep = (key in plan) ? plan[key] : ""
            st = "untouched"; cur = ""
            if (key in gen && gen[key] == "active") {
                st = "active"
                n2 = split(gen_src[key], seg, "/")
                cur = seg[n2]
            } else if (key in gen && gen[key] == "broken") {
                st = "broken"
                cur = "theme-copy"
            } else if (rep != "") {
                st = "pending"
            }
            if (size == "") size = 0
            gsub(/\\/, "\\\\", name); gsub(/"/, "\\\"", name)
            gsub(/\\/, "\\\\", part); gsub(/"/, "\\\"", part)
            gsub(/\\/, "\\\\", rep); gsub(/"/, "\\\"", rep)
            gsub(/\\/, "\\\\", cur); gsub(/"/, "\\\"", cur)
            if (!first) printf ","
            first = 0
            printf "{\"name\":\"%s\",\"partition\":\"%s\",\"role\":\"%s\",\"risk\":\"%s\",\"size\":%s,\"replace\":\"%s\",\"state\":\"%s\",\"current\":\"%s\"}", name, part, role, risk, size, rep, st, cur
        }
        END { printf "]}\n" }
        ' "$CLASS_FILE" > "$SLOT_TMP"
        AWK_RC=$?
        if [ "$AWK_RC" -ne 0 ] || [ ! -s "$SLOT_TMP" ]; then
            printf '{"ok":false,"error":"槽位结果生成失败（解析器退出码：%s）","slots":[]}' "$AWK_RC" > "$SLOT_TMP"
        fi
    fi

    BOOT_ID_NOW=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
    [ -n "$BOOT_ID_NOW" ] || BOOT_ID_NOW=$(getprop ro.boot.bootreason 2>/dev/null)
    TXN_NOW=$(cat "$MODDIR/config/mount-txn" "$MODDIR/backup/theme-orig/applied.sha256" 2>/dev/null | md5sum | awk '{print $1}')
    SLOT_NOW=$({ printf '%s\n' "$BOOT_ID_NOW" "$TXN_NOW"; getprop ro.build.fingerprint 2>/dev/null; sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -1; for k in current cjk latin level; do printf '%s=' "$k"; cat "$MODDIR/config/$k" 2>/dev/null; done; } | md5sum | awk '{print $1}')
    if [ -s "$SLOT_TMP" ] && [ "$WORK_KEY" = "$SLOT_NOW" ]; then
        # 成功和失败都缓存本次结果，避免失败时前端不断触发同一轮扫描。
        mv -f "$SLOT_TMP" "$SLOT_CACHE" && printf '%s' "$WORK_KEY" > "$SLOT_CACHE_KEY"
    fi
    rm -f "$CLASS_FILE" "$PLAN_FILE" "$GEN_FILE" 2>/dev/null
    rm -rf "$SLOT_LOCK" 2>/dev/null
    trap - EXIT HUP INT TERM
    exit 0
    ;;
apply)
    [ ! -f "$CONFDIR/manual" ] || { echo '{"ok":false,"error":"当前处于手动覆盖模式，请先还原系统字体后再使用自动应用"}'; exit 1; }
    N="$1"; MODE="${2:-global}"
    case "$N" in ''|*/*|..*) echo '{"ok":false,"error":"非法字体名"}'; exit 1 ;; esac
    case "$MODE" in global|cjk|latin) ;; *) echo '{"ok":false,"error":"应用模式只能是 global / cjk / latin"}'; exit 1 ;; esac
    if _is_k100pm; then _theme_exact apply "$N"; fi
    ROM_NOW=$(sh "$MODDIR/engine/detector.sh" rom 2>/dev/null)
    case "$ROM_NOW:$MODE" in
        HyperOS:cjk|HyperOS:latin|MIUI:cjk|MIUI:latin)
            echo '{"ok":false,"error":"HyperOS/MIUI 当前主题字体链只有单一入口，不支持中文与英文分别应用"}'
            exit 1
            ;;
    esac
    F="$FONTS/$N"
    [ -f "$F" ] || { echo '{"ok":false,"error":"字体不存在"}'; exit 1; }
    case "$(od -An -tx1 -N4 "$F" 2>/dev/null | tr -d ' \n')" in
        00010000|4f54544f|74746366|74727565) ;;
        *) echo '{"ok":false,"error":"不是有效的字体文件"}'; exit 1 ;;
    esac
    VALIDATION=$(_validate_font_file "$F")
    case "$VALIDATION" in
        *'"ok":true'*) ;;
        *) printf '{"ok":false,"error":"字体完整性校验失败","detail":%s}\n' "$(jstr "$VALIDATION")"; exit 1 ;;
    esac

    mkdir -p "$MODDIR/config"

    # 应用配置先做快照。后端返回失败（包括安全管理模式）时恢复旧配置，
    # 防止“应用失败但 current 已改写”，导致下次开机守卫撤销原有字体。
    APPLY_SAVE="$CONFDIR/.apply-state.$$"
    mkdir -p "$APPLY_SAVE" || { echo '{"ok":false,"error":"无法创建应用状态快照"}'; exit 1; }
    for key in current cjk latin previous history; do
        if [ -f "$CONFDIR/$key" ]; then
            cp -p "$CONFDIR/$key" "$APPLY_SAVE/$key" 2>/dev/null || {
                rm -rf "$APPLY_SAVE" 2>/dev/null
                echo '{"ok":false,"error":"应用状态快照失败"}'; exit 1
            }
        else
            : > "$APPLY_SAVE/.absent-$key"
        fi
    done

    # 记录上一个全局字体，供回滚
    if [ -f "$CONFDIR/current" ]; then
        PREV=$(cat "$CONFDIR/current" 2>/dev/null | tr -d '\r\n')
        [ -n "$PREV" ] && [ "$PREV" != "$N" ] && printf '%s' "$PREV" > "$CONFDIR/previous"
    fi

    # 使用历史（最近 8 个，去重，最新在前）
    printf '%s\n' "$N" > "$CONFDIR/.hist.new"
    [ -f "$CONFDIR/history" ] && cat "$CONFDIR/history" >> "$CONFDIR/.hist.new" 2>/dev/null
    awk '!seen[$0]++' "$CONFDIR/.hist.new" 2>/dev/null | head -8 > "$CONFDIR/history"
    rm -f "$CONFDIR/.hist.new" 2>/dev/null

    case "$MODE" in
        cjk)
            printf '%s' "$N" > "$CONFDIR/cjk.new" && mv -f "$CONFDIR/cjk.new" "$CONFDIR/cjk"
            ;;
        latin)
            printf '%s' "$N" > "$CONFDIR/latin.new" && mv -f "$CONFDIR/latin.new" "$CONFDIR/latin"
            ;;
        *)
            printf '%s' "$N" > "$CONFDIR/current.new" && mv -f "$CONFDIR/current.new" "$CONFDIR/current"
            rm -f "$CONFDIR/cjk" "$CONFDIR/latin" 2>/dev/null
            ;;
    esac

    APPLY_OUT=$(sh "$MODDIR/bin/mount.sh" 2>&1)
    APPLY_RC=$?
    if [ "$APPLY_RC" -eq 0 ] && printf '%s' "$APPLY_OUT" | grep -q '"ok":true'; then
        rm -rf "$APPLY_SAVE" 2>/dev/null
        printf '%s\n' "$APPLY_OUT"
    else
        for key in current cjk latin previous history; do
            if [ -f "$APPLY_SAVE/.absent-$key" ]; then
                rm -f "$CONFDIR/$key" 2>/dev/null
            elif [ -f "$APPLY_SAVE/$key" ]; then
                cp -p "$APPLY_SAVE/$key" "$CONFDIR/$key" 2>/dev/null
            fi
        done
        rm -rf "$APPLY_SAVE" 2>/dev/null
        [ -n "$APPLY_OUT" ] && printf '%s\n' "$APPLY_OUT" || echo '{"ok":false,"error":"应用失败且后端无输出"}'
        exit 1
    fi
    ;;
rollback)
    if _is_k100pm; then _theme_exact rollback; fi
    [ ! -f "$CONFDIR/manual" ] || { echo '{"ok":false,"error":"当前处于手动覆盖模式，请先还原系统字体后再执行自动回退"}'; exit 1; }
    PREV=$(cat "$CONFDIR/previous" 2>/dev/null | tr -d '\r\n')
    [ -n "$PREV" ] || { echo '{"ok":false,"error":"没有可回退的字体"}'; exit 1; }
    [ -f "$FONTS/$PREV" ] || { echo '{"ok":false,"error":"上一个字体已从库中删除"}'; exit 1; }

    ROLLBACK_SAVE="$CONFDIR/.rollback-state.$$"
    mkdir -p "$ROLLBACK_SAVE" || { echo '{"ok":false,"error":"无法创建回退状态快照"}'; exit 1; }
    for key in current cjk latin previous; do
        if [ -f "$CONFDIR/$key" ]; then
            cp -p "$CONFDIR/$key" "$ROLLBACK_SAVE/$key" 2>/dev/null || {
                rm -rf "$ROLLBACK_SAVE" 2>/dev/null
                echo '{"ok":false,"error":"回退状态快照失败"}'; exit 1
            }
        else
            : > "$ROLLBACK_SAVE/.absent-$key"
        fi
    done

    printf '%s' "$PREV" > "$CONFDIR/current.new" && mv -f "$CONFDIR/current.new" "$CONFDIR/current" || {
        rm -rf "$ROLLBACK_SAVE" 2>/dev/null
        echo '{"ok":false,"error":"写入回退字体失败"}'; exit 1
    }
    rm -f "$CONFDIR/cjk" "$CONFDIR/latin" "$CONFDIR/previous" 2>/dev/null
    ROLLBACK_OUT=$(sh "$MODDIR/bin/mount.sh" 2>&1)
    ROLLBACK_RC=$?
    if [ "$ROLLBACK_RC" -eq 0 ] && printf '%s' "$ROLLBACK_OUT" | grep -q '"ok":true'; then
        rm -rf "$ROLLBACK_SAVE" 2>/dev/null
        printf '%s\n' "$ROLLBACK_OUT"
    else
        for key in current cjk latin previous; do
            if [ -f "$ROLLBACK_SAVE/.absent-$key" ]; then
                rm -f "$CONFDIR/$key" 2>/dev/null
            elif [ -f "$ROLLBACK_SAVE/$key" ]; then
                cp -p "$ROLLBACK_SAVE/$key" "$CONFDIR/$key" 2>/dev/null
            fi
        done
        rm -rf "$ROLLBACK_SAVE" 2>/dev/null
        [ -n "$ROLLBACK_OUT" ] && printf '%s\n' "$ROLLBACK_OUT" || echo '{"ok":false,"error":"回退失败且后端无输出"}'
        exit 1
    fi
    ;;

# 把 tools-out 里的产物导入字体库
import-out)
    N="$1"
    case "$N" in ''|.*|*/*) echo '{"ok":false,"error":"非法文件名"}'; exit 1 ;; esac
    printf '%s' "$N" | LC_ALL=C grep '[[:cntrl:]]' >/dev/null 2>&1 && { echo '{"ok":false,"error":"文件名不能包含控制字符"}'; exit 1; }
    SRC="$TOOLSOUT/$N"
    [ -f "$SRC" ] || { echo '{"ok":false,"error":"产物不存在"}'; exit 1; }
    for key in current cjk latin; do
        active=$(cat "$CONFDIR/$key" 2>/dev/null | tr -d '\r\n')
        [ "$active" != "$N" ] || { echo '{"ok":false,"error":"不能覆盖正在使用的字体"}'; exit 1; }
    done
    mkdir -p "$FONTS" || { echo '{"ok":false,"error":"无法创建字体库"}'; exit 1; }
    TMP_IMPORT="$FONTS/.import-$$.tmp"
    cp -f "$SRC" "$TMP_IMPORT" 2>/dev/null || { rm -f "$TMP_IMPORT"; echo '{"ok":false,"error":"导入复制失败"}'; exit 1; }
    VALIDATION=$(_validate_font_file "$TMP_IMPORT")
    case "$VALIDATION" in
        *'"ok":true'*) ;;
        *) rm -f "$TMP_IMPORT" 2>/dev/null; printf '{"ok":false,"error":"导入字体校验失败","detail":%s}\n' "$(jstr "$VALIDATION")"; exit 1 ;;
    esac
    chmod 0644 "$TMP_IMPORT" 2>/dev/null
    mv -f "$TMP_IMPORT" "$FONTS/$N" 2>/dev/null || { rm -f "$TMP_IMPORT"; echo '{"ok":false,"error":"导入提交失败"}'; exit 1; }
    printf '{"ok":true,"imported":%s,"size":%s}\n' "$(jstr "$N")" "$(stat -c %s "$FONTS/$N" 2>/dev/null || echo 0)"
    ;;

set-level)
    L="$1"
    case "$L" in
        safe|core|all) ;;
        *) echo '{"ok":false,"error":"level 只能是 safe / core / all"}'; exit 1 ;;
    esac
    mkdir -p "$MODDIR/config"
    printf '%s' "$L" > "$CONFDIR/level"
    if [ -f "$CONFDIR/current" ] || [ -f "$CONFDIR/cjk" ] || [ -f "$CONFDIR/latin" ]; then
        sh "$MODDIR/bin/mount.sh"
    else
        echo "{\"ok\":true,\"level\":\"$L\"}"
    fi
    ;;

clear-split)
    rm -f "$CONFDIR/cjk" "$CONFDIR/latin" 2>/dev/null
    if [ -f "$CONFDIR/current" ]; then
        sh "$MODDIR/bin/mount.sh"
    else
        echo '{"ok":true,"cleared":true}'
    fi
    ;;
restore)
    if _is_k100pm; then _theme_exact rollback; fi
    sh "$MODDIR/bin/restore.sh"
    ;;

# ---------- 删除字体 ----------
font-del)
    N="$1"
    case "$N" in ''|*/*|..*) echo '{"ok":false,"error":"非法文件名"}'; exit 1 ;; esac
    F="$FONTS/$N"
    [ -f "$F" ] || { echo '{"ok":false,"error":"字体不存在"}'; exit 1; }
    for key in current cjk latin; do
        active=$(cat "$CONFDIR/$key" 2>/dev/null | tr -d '\r\n')
        if [ "$active" = "$N" ]; then
            echo '{"ok":false,"error":"该字体正在使用，请先切换字体或还原系统字体"}'
            exit 1
        fi
    done
    rm -f "$F" && echo '{"ok":true}'
    ;;

# ---------- 字体体检（支持指定 TTC face）----------
inspect)
    N="$1"; FACE="${2:-0}"
    case "$N" in
        /*)   F="$N" ;;
        */*)  F="$MODDIR/$N" ;;
        *)    F="$FONTS/$N" ;;
    esac
    [ -f "$F" ] || { echo '{"ok":false,"error":"字体不存在"}'; exit 1; }
    case "$FACE" in ''|*[!0-9]*) echo '{"ok":false,"error":"TTC 面索引无效"}'; exit 1 ;; esac

    SIZE=$(stat -c %s "$F" 2>/dev/null || echo 0)
    if is_ttc "$F"; then
        NFD=$(u32 "$F" 8)
        [ "$FACE" -lt "$NFD" ] 2>/dev/null || { echo '{"ok":false,"error":"TTC 面索引超出范围"}'; exit 1; }
        BASE=$(u32 "$F" $((12 + FACE * 4)))
    else
        [ "$FACE" -eq 0 ] || { echo '{"ok":false,"error":"普通字体只有第 0 面"}'; exit 1; }
        NFD=1
        BASE=0
    fi
    case "$BASE" in ''|*[!0-9]*) echo '{"ok":false,"error":"字体面偏移无效"}'; exit 1 ;; esac

    VER=$(dd if="$F" bs=1 skip="$BASE" count=4 2>/dev/null | xxd -p | tr -d '\n')
    FAMILY=$(name_field "$F" 1 "$BASE")
    FULL=$(name_field "$F" 4 "$BASE")
    SUB=$(name_field "$F" 2 "$BASE")
    VSTR=$(name_field "$F" 5 "$BASE")
    WT=$(font_weight "$F" "$BASE")
    GL=$(glyph_count "$F" "$BASE")
    VF=$(is_variable "$F" "$BASE")
    TAGS=$(table_tags "$F" "$BASE")
    NT=$(num_tables "$F" "$BASE")
    AXES=$(fvar_axes "$F" "$BASE" 2>/dev/null)
    CAP=$(weight_capability "$F" "$BASE")

    printf '{"ok":true,"ttc":%s,"faceIndex":%s,"fontsInTtc":%s,"sfnt":%s,"family":%s,"fullName":%s,"subFamily":%s,"version":%s,"weight":%s,"glyphs":%s,"variable":%s,"numTables":%s,"size":%s,"axes":%s,"weightCap":%s,"tables":[%s]}\n' \
        "$([ "$NFD" -gt 1 ] && echo true || echo false)" "$FACE" "$NFD" "$(jstr "$VER")" \
        "$(jstr "$FAMILY")" "$(jstr "$FULL")" "$(jstr "$SUB")" "$(jstr "$VSTR")" \
        "$(jstr "$WT")" "$(jstr "$GL")" "$([ "$VF" = "1" ] && echo true || echo false)" \
        "$NT" "$SIZE" "$(jstr "$AXES")" "$(jstr "$CAP")" \
        "$(printf '%s' "$TAGS" | tr ' ' '\n' | grep -v '^$' | sed 's/.*/"&"/' | tr '\n' ',' | sed 's/,$//')"
    ;;
# ---------- 体积分析（先按大小筛选，再对候选文件计算哈希并 cmp 复核）----------
size)
    TMPROOT="$MODDIR/tmp"
    mkdir -p "$TMPROOT" 2>/dev/null || { echo '{"ok":false,"error":"无法创建分析目录"}'; exit 1; }
    chmod 0700 "$TMPROOT" 2>/dev/null
    TMPD="$TMPROOT/size.$$"
    (umask 077; mkdir "$TMPD") 2>/dev/null || { echo '{"ok":false,"error":"分析任务已占用"}'; exit 1; }
    trap 'rm -rf "$TMPD" 2>/dev/null' EXIT HUP INT TERM
    LIST="$TMPD/files.tsv"; CAND="$TMPD/candidate-sizes"; HASHES="$TMPD/hashes.tsv"; DUPHASH="$TMPD/duplicate-hashes"; VERIFIED="$TMPD/verified.tsv"
    : > "$LIST"; : > "$HASHES"; : > "$VERIFIED"
    TOTAL=0; CNT=0
    for f in "$FONTS"/*.ttf "$FONTS"/*.otf "$FONTS"/*.ttc; do
        [ -f "$f" ] || continue
        n=$(basename "$f")
        sz=$(stat -c %s "$f" 2>/dev/null || echo 0)
        case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
        TOTAL=$((TOTAL + sz)); CNT=$((CNT + 1))
        printf '%s\t%s\n' "$sz" "$n" >> "$LIST"
    done
    awk -F '\t' '{c[$1]++} END {for (s in c) if (c[s] > 1) print s}' "$LIST" > "$CAND"
    if [ -s "$CAND" ]; then
        while IFS="$(printf '\t')" read -r sz n; do
            grep -F -x -e "$sz" "$CAND" >/dev/null 2>&1 || continue
            f="$FONTS/$n"
            h=$(md5sum "$f" 2>/dev/null | awk 'NR==1 {print $1}')
            [ -n "$h" ] && printf '%s\t%s\t%s\n' "$h" "$sz" "$n" >> "$HASHES"
        done < "$LIST"
    fi
    awk -F '\t' '{c[$1]++; names[$1]=names[$1] (names[$1] ? " | " : "") $3} END {for (h in c) if (c[h] > 1) print h "\t" names[h]}' "$HASHES" > "$DUPHASH"
    GROUPS=0; RECLAIM=0
    while IFS="$(printf '\t')" read -r h names; do
        [ -n "$h" ] || continue
        FIRST=""; GROUP="$TMPD/group.$$"; : > "$GROUP"
        while IFS="$(printf '\t')" read -r hh sz n; do
            [ "$hh" = "$h" ] || continue
            if [ -z "$FIRST" ]; then FIRST="$n"; printf '%s\t%s\n' "$n" "$sz" >> "$GROUP"; continue; fi
            if cmp -s "$FONTS/$FIRST" "$FONTS/$n" 2>/dev/null; then
                printf '%s\t%s\n' "$n" "$sz" >> "$GROUP"
            fi
        done < "$HASHES"
        GC=$(wc -l < "$GROUP" | tr -d ' ')
        if [ "$GC" -gt 1 ]; then
            GROUPS=$((GROUPS + 1))
            GSIZE=$(awk -F '\t' 'NR==1 {print $2}' "$GROUP")
            RECLAIM=$((RECLAIM + GSIZE * (GC - 1)))
            while IFS="$(printf '\t')" read -r gn gs; do
                printf '%s\t%s\t%s\n' "$h" "$gs" "$gn" >> "$VERIFIED"
            done < "$GROUP"
        fi
        rm -f "$GROUP"
    done < "$DUPHASH"
    TXT="字体库共 $CNT 个文件，合计 $((TOTAL / 1024)) KB。"
    TXT="$TXT\n重复文件组：$GROUPS"
    TXT="$TXT\n可回收空间（按完全相同文件估算）：$((RECLAIM / 1024)) KB"
    if [ -s "$VERIFIED" ]; then
        TXT="$TXT\n\n重复明细（已逐字节复核）："
        while IFS="$(printf '\t')" read -r h sz n; do
            TXT="$TXT\n$n（$((sz / 1024)) KB）"
        done < "$VERIFIED"
    fi
    printf '{"ok":true,"count":%s,"total":%s,"dupGroups":%s,"reclaimable":%s,"text":%s}\n' \
        "$CNT" "$TOTAL" "$GROUPS" "$RECLAIM" "$(jstr "$(printf '%b' "$TXT")")"
    ;;
# ---------- 字重写入 ----------
set-weight)
    N="$1"; W="$2"
    F="$FONTS/$N"
    [ -f "$F" ] || { echo '{"ok":false,"error":"字体不存在"}'; exit 1; }
    case "$W" in ''|*[!0-9]*) echo '{"ok":false,"error":"字重必须是数字"}'; exit 1 ;; esac
    [ "$W" -ge 100 ] && [ "$W" -le 900 ] || { echo '{"ok":false,"error":"字重范围 100-900"}'; exit 1; }

    OFF=$(font_weight_offset "$F" 0) || { echo '{"ok":false,"error":"没有 OS/2 表"}'; exit 1; }

    # 备份一次
    [ -f "$F.orig" ] || cp -f "$F" "$F.orig" 2>/dev/null

    wr_u16 "$W" "$F" "$OFF"

    NEW=$(font_weight "$F" 0)
    printf '{"ok":true,"weight":%s,"text":%s}\n' "$(jstr "$NEW")" \
        "$(jstr "已写入 usWeightClass = $NEW
原文件备份为 $(basename "$F").orig")"
    ;;

# ---------- 字体瘦身 ----------
slim) sh "$MODDIR/bin/slim.sh" "$1" "${2:-safe}" ;;

# ---------- TTC ----------
ttc-split) sh "$MODDIR/bin/ttc.sh" split "$1" ;;
ttc-pack)  sh "$MODDIR/bin/ttc.sh" pack "$1" ;;

# ---------- 更新 ----------
update-check)   sh "$MODDIR/bin/update.sh" check ;;
update-install) sh "$MODDIR/bin/update.sh" install ;;

# ---------- 字体覆盖范围 ----------
coverage)
    ROM_NOW=$(sh "$MODDIR/engine/detector.sh" rom 2>/dev/null)
    LEVEL=$(cat "$CONFDIR/level" 2>/dev/null | tr -d '\r\n')
    [ -n "$LEVEL" ] || LEVEL=core
    PLAN=$(sh "$MODDIR/engine/planner.sh" tsv 2>/dev/null)
    TARGETS=$(printf '%s\n' "$PLAN" | awk -F '\t' 'NF >= 3 && $1 != "" {n++} END {print n+0}')
    PARTS=$(printf '%s\n' "$PLAN" | awk -F '\t' 'NF >= 3 && $1 != "" {c[$3]++} END {for (p in c) printf "%s:%d ",p,c[p]}')
    case "$ROM_NOW" in
        HyperOS|MIUI)
            TXT="ROM：$ROM_NOW
当前策略：主题字体单入口（theme-copy）
当前计划目标：$TARGETS 个（主题链入口）
覆盖等级：实验性 / 部分覆盖，不能认定为完整系统字体覆盖
写入位置：/data/system/theme/fonts/Roboto-Regular.ttf
验证边界：文件与 theme_webview 链校验通过，只能证明主题字体链文件已替换；不能证明所有系统 family、各字重、fallback、SystemUI 原生文本及第三方应用均已使用新字体。
说明：HyperOS/MIUI 的真实字体配置由设备版本决定。必须先读取本机 fonts.xml、hyper_fonts.xml、fonts_customization.xml 和运行时 FontManagerService 配置，再生成分区级覆盖计划。"
            ;;
        *)
            TXT="ROM：$ROM_NOW
当前策略：Root 管理器 systemless overlay
当前覆盖等级：$LEVEL
计划目标：$TARGETS 个字体槽位
分区分布：$PARTS
验证边界：计划目标仅代表当前扫描与分类命中的槽位；不代表每个应用的 Typeface 请求或实际字形渲染均已验证。应用内置字体、游戏自绘文字及未纳入系统配置的字体不受保证。"
            ;;
    esac
    printf '{"ok":true,"rom":%s,"strategy":%s,"targets":%s,"level":%s,"text":%s}\n' \
        "$(jstr "$ROM_NOW")" "$(jstr "$([ "$ROM_NOW" = HyperOS ] || [ "$ROM_NOW" = MIUI ] && echo theme-copy || echo module-overlay)")" \
        "$TARGETS" "$(jstr "$LEVEL")" "$(jstr "$TXT")"
    ;;

# ---------- 一键诊断 ----------
diag)
    R1="OmniFont 诊断报告"
    R2="时间: $(date '+%Y-%m-%d %H:%M:%S')"
    R3="版本: $(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -1)"
    ENV=$(sh "$MODDIR/engine/detector.sh" json 2>/dev/null)
    ADP=$(sh "$MODDIR/engine/adapter.sh" json 2>/dev/null)
    R4="环境: $(printf '%s' "$ENV" | sed 's/[{}"]//g; s/,/  /g')"
    R4b="适配: $(printf '%s' "$ADP" | sed 's/[{}"]//g')"

    R5="配置: current=$(cat "$CONFDIR/current" 2>/dev/null || echo -) cjk=$(cat "$CONFDIR/cjk" 2>/dev/null || echo -) latin=$(cat "$CONFDIR/latin" 2>/dev/null || echo -) level=$(cat "$CONFDIR/level" 2>/dev/null || echo core)"

    GEN=""
    if [ -d "$MODDIR/system/fonts" ]; then
        GEN=$(ls "$MODDIR/system/fonts" 2>/dev/null | tr '\n' ' ')
    fi
    R6="生成槽位($(ls "$MODDIR/system/fonts" 2>/dev/null | wc -l | tr -d ' ')): ${GEN:-无}"

    MN=""
    for p2 in /system/fonts/MiSansVF.ttf /system/fonts/Roboto-Regular.ttf /system/fonts/RobotoFlex-Regular.ttf /data/system/theme/fonts/Roboto-Regular.ttf; do
        [ -e "$p2" ] || continue
        real="$p2"
        [ -L "$real" ] && real=$(readlink -f "$real" 2>/dev/null)
        mount 2>/dev/null | grep -q " $real " && MN="$MN$(basename "$p2") "
    done
    R7="实际挂载: ${MN:-无}"

    R8="字体库: $(ls "$FONTS" 2>/dev/null | wc -l | tr -d ' ') 个"

    R9="开机标记: $([ -f "$CONFDIR/booting" ] && echo 有 || echo 无)  自动禁用: $([ -f "$CONFDIR/current.disabled" ] && echo 有过 || echo 无)"

    R10="最近日志:"
    LOGB=$(tail -8 "$LOG" 2>/dev/null)
    [ -z "$LOGB" ] && LOGB="(空)"

    TXT="$R1
$R2
$R3
$R4
$R4b

$R5
$R6
$R7
$R8
$R9

$R10
$LOGB"

    printf '{"ok":true,"text":%s}\n' "$(jstr "$TXT")"
    ;;

# ---------- 日志 ----------
log)
    if [ -f "$LOG" ]; then
        T=$(tail -60 "$LOG" 2>/dev/null)
    else
        T="（暂无日志）"
    fi
    printf '{"ok":true,"text":%s}\n' "$(jstr "$T")"
    ;;

log-clear)
    : > "$LOG" 2>/dev/null
    echo '{"ok":true}'
    ;;

*)
    echo "{\"ok\":false,\"error\":\"未知命令: $CMD\"}"
    exit 1
    ;;
esac
