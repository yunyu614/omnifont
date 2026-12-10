#!/system/bin/sh
# OmniFont Mount Backend - A 模式：管理器原生 magic mount
#
# 原理：把字体软链写进 $MODDIR/<partition>/fonts/，由管理器在开机时做
# magic mount 映射到系统对应分区。本后端只负责生成结构，不自己 mount。
#
# 接口：apply / verify / rollback / status
#
# 事务模型：
#   1. 在 $MODDIR/.staging_<txn>/ 下生成完整新结构
#   2. 逐槽位验证软链有效
#   3. 全部成功才替换正式目录（失败保留旧结构）
#   4. 事务记录写入 config/mount-txn（分区 + 槽位清单）
#
# 为什么必须 staged：
#   旧实现「先删后建」，一旦建到一半失败，系统字体结构就空了。

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/../.." 2>/dev/null && pwd)}
FONTS="$MODDIR/fonts"
CONFDIR="$MODDIR/config"
TXN="$CONFDIR/mount-txn"
TAB=$(printf '\t')

PARTS="system system_ext product vendor odm my_product my_stock mi_ext"

_known_part() {
    case "$1" in
        system|system_ext|product|vendor|odm|my_product|my_stock|mi_ext) return 0 ;;
    esac
    return 1
}
_safe_leaf() {
    case "$1" in ''|.|..|.*|*/*) return 1 ;; esac
    printf '%s' "$1" | LC_ALL=C grep '[[:cntrl:]]' >/dev/null 2>&1 && return 1
    return 0
}

# 计划里 slot 是否存在于第一列（精确匹配，不做模糊 grep）
_plan_has_slot() {
    awk -F'\t' -v p="$1" -v s="$2" '$1==s && $3==p{found=1; exit} END{exit !found}' "$3" 2>/dev/null
}

# 恢复一次被中断的正式目录切换。备份只包含本模块拥有的软链接。
_restore_backup() {
    rb="$1"
    [ -d "$rb" ] || return 0
    if [ ! -f "$rb/.ready" ]; then
        rm -rf "$rb" 2>/dev/null
        return 0
    fi
    for p in $PARTS; do
        d="$MODDIR/$p/fonts"
        [ -d "$d" ] || continue
        for f in "$d"/*.ttf "$d"/*.otf "$d"/*.ttc; do
            [ -L "$f" ] || continue
            t=$(readlink "$f" 2>/dev/null)
            case "$t" in "$FONTS"/*) rm -f "$f" 2>/dev/null ;; esac
        done
    done
    for p in $PARTS; do
        srcdir="$rb/$p/fonts"
        [ -d "$srcdir" ] || continue
        mkdir -p "$MODDIR/$p/fonts" 2>/dev/null
        for f in "$srcdir"/*.ttf "$srcdir"/*.otf "$srcdir"/*.ttc; do
            [ -L "$f" ] || continue
            base=$(basename "$f" 2>/dev/null)
            t=$(readlink "$f" 2>/dev/null)
            dest="$MODDIR/$p/fonts/$base"
            if [ -e "$dest" ] || [ -L "$dest" ]; then
                cur=$(readlink "$dest" 2>/dev/null)
                case "$cur" in "$FONTS"/*) rm -f "$dest" 2>/dev/null ;; *) continue ;; esac
            fi
            [ -n "$t" ] && ln -s "$t" "$dest" 2>/dev/null
        done
    done
    rm -rf "$rb" 2>/dev/null
}

_recover_backups() {
    for rb in "$MODDIR"/.rollback_*; do
        [ -d "$rb" ] || continue
        _restore_backup "$rb"
    done
}

_apply() {
    plan="$1"
    [ -f "$plan" ] || { echo '{"ok":false,"backend":"magic_mount","error":"计划文件不存在"}'; return 1; }

    # 先恢复上次在正式目录切换中被杀的事务，再清理未提交的暂存目录。
    _recover_backups
    rm -rf "$MODDIR"/.staging_* 2>/dev/null

    txn="mm-$(date '+%s')-$$"
    stage="$MODDIR/.staging_$txn"
    rm -rf "$stage" 2>/dev/null
    mkdir -p "$stage" 2>/dev/null || { echo '{"ok":false,"backend":"magic_mount","error":"无法创建暂存目录"}'; return 1; }

    # ---- 1. 在暂存区生成完整结构 ----
    n=0; skip=0
    parts_used=""
    : > "$stage/.plan" 2>/dev/null
    while IFS='	' read -r slot src part; do
        [ -n "$slot" ] && [ -n "$src" ] || continue
        _safe_leaf "$slot" && _safe_leaf "$src" || { skip=$((skip + 1)); continue; }
        _known_part "$part" || part="system"
        if [ ! -f "$FONTS/$src" ]; then
            skip=$((skip + 1))
            continue
        fi
        d="$stage/$part/fonts"
        mkdir -p "$d" 2>/dev/null
        if ln -sf "$FONTS/$src" "$d/$slot" 2>/dev/null; then
            n=$((n + 1))
            printf '%s\t%s\n' "$part" "$slot" >> "$stage/.plan"
            case " $parts_used " in *" $part "*) ;; *) parts_used="$parts_used $part" ;; esac
        else
            skip=$((skip + 1))
        fi
    done < "$plan"

    # 测试钩子：OMNI_TEST_KILL_STAGING=1 在暂存区生成后立刻自杀
    [ "${OMNI_TEST_KILL_STAGING:-0}" = "1" ] && { kill -9 $$ 2>/dev/null; }

    if [ "$n" -eq 0 ]; then
        rm -rf "$stage" 2>/dev/null
        printf '{"ok":false,"backend":"magic_mount","error":"没有可挂载的槽位","skipped":%d}\n' "$skip"
        return 1
    fi

    # ---- 2. 验证暂存区：每个软链必须指向存在的文件 ----
    broken=0
    while IFS='	' read -r p s; do
        [ -n "$p" ] && [ -n "$s" ] || continue
        f="$stage/$p/fonts/$s"
        if [ ! -L "$f" ]; then broken=$((broken + 1)); continue; fi
        t=$(readlink -f "$f" 2>/dev/null)
        [ -n "$t" ] && [ -f "$t" ] || broken=$((broken + 1))
    done < "$stage/.plan"

    if [ "$broken" -gt 0 ]; then
        rm -rf "$stage" 2>/dev/null
        printf '{"ok":false,"backend":"magic_mount","error":"暂存区校验失败","broken":%d}\n' "$broken"
        return 1
    fi

    # 测试钩子：OMNI_TEST_KILL_SWITCH=1 在替换前自杀
    [ "${OMNI_TEST_KILL_SWITCH:-0}" = "1" ] && { kill -9 $$ 2>/dev/null; }

    # ---- 3. 备份旧结构后替换正式目录 ----
    # 备份只收集指向本模块 fonts/ 的软链；用户和其它模块的链接绝不触碰。
    backup="$MODDIR/.rollback_$txn"
    mkdir -p "$backup" 2>/dev/null || {
        rm -rf "$stage" 2>/dev/null
        echo '{"ok":false,"backend":"magic_mount","error":"无法创建旧结构备份"}'; return 1
    }
    backup_fail=0
    for p in $PARTS; do
        old="$MODDIR/$p/fonts"
        [ -d "$old" ] || continue
        for f in "$old"/*.ttf "$old"/*.otf "$old"/*.ttc; do
            [ -L "$f" ] || continue
            t=$(readlink "$f" 2>/dev/null)
            case "$t" in "$FONTS"/*) ;; *) continue ;; esac
            mkdir -p "$backup/$p/fonts" 2>/dev/null || { backup_fail=1; continue; }
            base=$(basename "$f" 2>/dev/null)
            ln -s "$t" "$backup/$p/fonts/$base" 2>/dev/null || backup_fail=1
        done
    done
    if [ "$backup_fail" != "0" ]; then
        rm -rf "$backup" "$stage" 2>/dev/null
        echo '{"ok":false,"backend":"magic_mount","error":"旧结构备份失败，未修改现有挂载"}'; return 1
    fi
    : > "$backup/.ready" 2>/dev/null || {
        rm -rf "$backup" "$stage" 2>/dev/null
        echo '{"ok":false,"backend":"magic_mount","error":"无法标记旧结构备份"}'; return 1
    }

    # 只移除本模块自己创建的软链；不按文件名粗暴删除其它模块的链接。
    for p in $PARTS; do
        old="$MODDIR/$p/fonts"
        [ -d "$old" ] || continue
        for f in "$old"/*.ttf "$old"/*.otf "$old"/*.ttc; do
            [ -L "$f" ] || continue
            t=$(readlink "$f" 2>/dev/null)
            case "$t" in "$FONTS"/*) rm -f "$f" 2>/dev/null ;; esac
        done
    done

    # 把暂存区软链搬到正式位置。
    moved=0
    conflict=0
    while IFS='	' read -r p s; do
        [ -n "$p" ] && [ -n "$s" ] || continue
        d="$MODDIR/$p/fonts"
        mkdir -p "$d" 2>/dev/null
        dest="$d/$s"
        # 目标槽位若被用户文件或其它模块链接占用，必须中止，不能 ln -sf 覆盖。
        if [ -e "$dest" ] || [ -L "$dest" ]; then
            conflict=1
            continue
        fi
        src_link="$stage/$p/fonts/$s"
        if [ -L "$src_link" ]; then
            tgt=$(readlink "$src_link" 2>/dev/null)
            [ -n "$tgt" ] && ln -s "$tgt" "$dest" 2>/dev/null && moved=$((moved + 1))
        fi
    done < "$stage/.plan"

    if [ "$moved" != "$n" ] || [ "$conflict" != "0" ]; then
        _restore_backup "$backup"
        rm -rf "$stage" 2>/dev/null
        printf '{"ok":false,"backend":"magic_mount","error":"目标槽位冲突或结构提交不完整，旧结构已恢复","expected":%d,"moved":%d}\n' "$n" "$moved"
        return 1
    fi

    # 测试钩子：OMNI_TEST_KILL_BEFORE_TXN=1 在写事务记录前自杀
    [ "${OMNI_TEST_KILL_BEFORE_TXN:-0}" = "1" ] && { kill -9 $$ 2>/dev/null; }

    # ---- 4. 原子写入事务记录 ----
    mkdir -p "$CONFDIR" 2>/dev/null
    TXN_TMP="$TXN.tmp.$$"
    recorded=0
    if ! {
        echo "txn=$txn"
        echo "parts=$parts_used"
        echo "count=$n"
        echo "time=$(date '+%Y-%m-%d %H:%M:%S')"
        echo "---"
        for p in $parts_used; do
            for f in "$MODDIR/$p/fonts"/*.ttf "$MODDIR/$p/fonts"/*.otf "$MODDIR/$p/fonts"/*.ttc; do
                [ -L "$f" ] || continue
                t=$(readlink "$f" 2>/dev/null)
                case "$t" in "$FONTS"/*) ;; *) continue ;; esac
                printf '%s\t%s\n' "$p" "$(basename "$f" 2>/dev/null)"
                recorded=$((recorded + 1))
            done
        done
    } > "$TXN_TMP" 2>/dev/null; then
        rm -f "$TXN_TMP" 2>/dev/null
        _restore_backup "$backup"
        rm -rf "$stage" 2>/dev/null
        echo '{"ok":false,"backend":"magic_mount","error":"事务记录写入失败，旧结构已恢复"}'; return 1
    fi
    if [ "$recorded" -ne "$n" ] || ! mv -f "$TXN_TMP" "$TXN" 2>/dev/null; then
        rm -f "$TXN_TMP" 2>/dev/null
        _restore_backup "$backup"
        rm -rf "$stage" 2>/dev/null
        echo '{"ok":false,"backend":"magic_mount","error":"事务记录校验失败，旧结构已恢复"}'; return 1
    fi

    # 事务记录已经原子提交：先撤销恢复标记，再清理备份。
    # 若清理过程被杀，残留目录不会被误认为未完成切换而回滚新结构。
    rm -f "$backup/.ready" 2>/dev/null
    rm -rf "$backup" "$stage" 2>/dev/null
    printf '{"ok":true,"backend":"magic_mount","txn":"%s","applied":%d,"skipped":%d,"partitions":"%s"}\n' \
        "$txn" "$n" "$skip" "$(printf '%s' "$parts_used" | sed 's/^ //')"
}

_verify() {
    # 只认事务记录里的分区与槽位；没有记录时按旧结构全分区检查
    if [ ! -f "$TXN" ]; then
        printf '{"ok":false,"backend":"magic_mount","error":"无事务记录，无法验证"}\n'
        return 0
    fi

    total=0; ok=0; bad=0
    badlist=""
    in_body=0
    while IFS='	' read -r p s; do
        [ "$p" = "---" ] && { in_body=1; continue; }
        [ "$in_body" = "1" ] || continue
        [ -n "$p" ] && [ -n "$s" ] || continue
        total=$((total + 1))
        if ! _known_part "$p" || ! _safe_leaf "$s"; then
            bad=$((bad + 1)); badlist="$badlist invalid:$p/$s"; continue
        fi
        f="$MODDIR/$p/fonts/$s"
        # 两种合法形态：
        #   1) 软链 → $MODDIR/fonts/<font>（常规槽位）
        #   2) 真文件（用于覆盖系统里本身就是软链的槽位，
        #      例如 HyperOS 的 /system/fonts/MiSansVF.ttf -> /product/fonts/...）
        if [ -L "$f" ]; then
            t=$(readlink -f "$f" 2>/dev/null)
            if [ -n "$t" ] && [ -f "$t" ]; then
                ok=$((ok + 1))
            else
                bad=$((bad + 1)); badlist="$badlist $p/$s"
            fi
        elif [ -f "$f" ] && [ -s "$f" ]; then
            ok=$((ok + 1))
        else
            bad=$((bad + 1)); badlist="$badlist $p/$s"
        fi
    done < "$TXN"

    if [ "$total" -eq 0 ]; then
        printf '{"ok":false,"backend":"magic_mount","error":"事务记录为空"}\n'
        return 0
    fi

    if [ "$bad" -eq 0 ]; then
        printf '{"ok":true,"backend":"magic_mount","total":%d,"verified":%d,"weak":false}\n' "$total" "$ok"
    else
        printf '{"ok":false,"backend":"magic_mount","total":%d,"verified":%d,"broken":%d,"brokenList":"%s"}\n' \
            "$total" "$ok" "$bad" "$(printf '%s' "$badlist" | sed 's/^ //')"
    fi
}

_rollback() {
    # 只清理事务记录里登记过的分区/槽位
    n=0
    if [ -f "$TXN" ]; then
        in_body=0
        while IFS='	' read -r p s; do
            [ "$p" = "---" ] && { in_body=1; continue; }
            [ "$in_body" = "1" ] || continue
            [ -n "$p" ] && [ -n "$s" ] || continue
            _known_part "$p" && _safe_leaf "$s" || continue
            f="$MODDIR/$p/fonts/$s"
            [ -L "$f" ] && rm -f "$f" 2>/dev/null && n=$((n + 1))
        done < "$TXN"
        rm -f "$TXN" 2>/dev/null
    else
        # 无事务记录：保守处理，只删本模块创建的软链（不删普通文件）
        for p in $PARTS; do
            d="$MODDIR/$p/fonts"
            [ -d "$d" ] || continue
            for f in "$d"/*.ttf "$d"/*.otf "$d"/*.ttc; do
                [ -L "$f" ] || continue
                t=$(readlink "$f" 2>/dev/null)
                case "$t" in "$FONTS"/*) rm -f "$f" 2>/dev/null && n=$((n + 1)) ;; esac
            done
        done
    fi

    # 兜底：切换后被杀会导致事务记录与磁盘结构不一致，
    # 按记录清不干净。这里再扫一遍「软链指向本模块 fonts/ 的」全部清掉，
    # 只认 readlink 指向 $FONTS 的，不碰用户手放的软链。
    for p in $PARTS; do
        d="$MODDIR/$p/fonts"
        [ -d "$d" ] || continue
        for f in "$d"/*.ttf "$d"/*.otf "$d"/*.ttc; do
            [ -L "$f" ] || continue
            t=$(readlink "$f" 2>/dev/null)
            case "$t" in
                "$FONTS"/*) rm -f "$f" 2>/dev/null && n=$((n + 1)) ;;
            esac
        done
    done
    # 若正式目录切换中断，先恢复备份的旧软链结构。
    _recover_backups
    rm -rf "$MODDIR"/.staging_* 2>/dev/null
    printf '{"ok":true,"backend":"magic_mount","rolledBack":true,"removed":%d}\n' "$n"
}

_status() {
    if [ -f "$TXN" ]; then
        sed -n '1,4p' "$TXN" 2>/dev/null
        c=$(awk 'f{n++} /^---$/{f=1} END{print n+0}' "$TXN" 2>/dev/null)
        echo "slots=$c"
    else
        echo "txn=none"
    fi
}

case "$1" in
    apply)    _apply "$2" ;;
    verify)   _verify ;;
    rollback) _rollback ;;
    status)   _status ;;
    *)        echo "用法: magic_mount.sh apply <plan>|verify|rollback|status" ;;
esac
