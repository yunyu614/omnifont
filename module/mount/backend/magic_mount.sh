#!/system/bin/sh
# OmniFont Mount Backend - manager-native systemless overlay.
# Module files live under $MODDIR/system/<partition>/fonts; payloads are
# regular files labeled system_file, never symlinks back into /data/adb.

if [ -z "$MODDIR" ]; then MODDIR=$(cd -- "$(dirname -- "$0")/../.." 2>/dev/null && pwd); fi
FONTS=${OFX_MOUNT_FONTS_DIR:-"$MODDIR/fonts"}
CONFDIR="$MODDIR/config"
TXN="$CONFDIR/mount-txn"
TAB=$(printf '\t')
PARTS="system system_ext product vendor odm"
LEGACY_PARTS="system system_ext product vendor odm my_product my_stock mi_ext"
SYSTEM_ROOT="/system"
[ -n "$OMNI_SYSTEM_ROOT" ] && SYSTEM_ROOT="$OMNI_SYSTEM_ROOT"

_known_part() {
    case "$1" in system|system_ext|product|vendor|odm) return 0 ;; esac
    return 1
}

_safe_leaf() {
    case "$1" in ''|.|..|.*|*/*) return 1 ;; esac
    printf '%s' "$1" | LC_ALL=C grep '[[:cntrl:]]' >/dev/null 2>&1 && return 1
    return 0
}

_module_fonts_dir() {
    _part="$1"
    _root="$2"
    case "$_part" in
        system) printf '%s/system/fonts' "$_root" ;;
        system_ext|product|vendor|odm) printf '%s/system/%s/fonts' "$_root" "$_part" ;;
        *) return 1 ;;
    esac
}

_system_fonts_dir() {
    _part="$1"
    case "$_part" in
        system) printf '%s/fonts' "$SYSTEM_ROOT" ;;
        system_ext|product|vendor|odm) printf '%s/%s/fonts' "$SYSTEM_ROOT" "$_part" ;;
        *) return 1 ;;
    esac
}

_hash_file() {
    [ -f "$1" ] || return 1
    command -v sha256sum >/dev/null 2>&1 || return 1
    sha256sum "$1" 2>/dev/null | awk 'NR==1 {print $1}'
}

_set_system_context() {
    [ "$OMNI_TEST_MODE" = "1" ] && return 0
    mode=$(getenforce 2>/dev/null)
    case "$mode" in
        Disabled|disabled) return 0 ;;
    esac
    command -v chcon >/dev/null 2>&1 || return 1
    chcon u:object_r:system_file:s0 "$1" 2>/dev/null
}

_txn_has_slot() {
    [ -f "$3" ] || return 1
    awk -F '\t' -v p="$1" -v s="$2" '$1==p && $2==s {found=1; exit} END{exit !found}' "$3" 2>/dev/null
}

_txn_hash() {
    [ -f "$TXN" ] || return 0
    awk -F '\t' -v p="$1" -v s="$2" '$1==p && $2==s {print $4; exit}' "$TXN" 2>/dev/null
}

_new_hash() {
    awk -F '\t' -v p="$1" -v s="$2" '$1==p && $2==s {print $4; exit}' "$3" 2>/dev/null
}

_backup_has_slot() {
    awk -F '\t' -v p="$1" -v s="$2" '$1==p && $2==s {found=1; exit} END{exit !found}' "$3" 2>/dev/null
}

_restore_backup() {
    rb="$1"
    [ -d "$rb" ] || return 0
    if [ ! -f "$rb/.ready" ]; then
        rm -rf "$rb" 2>/dev/null
        return 0
    fi

    if [ -f "$rb/.plan" ]; then
        while IFS="$TAB" read -r p slot had_old new_hash; do
            [ -n "$p" ] && [ -n "$slot" ] || continue
            _known_part "$p" && _safe_leaf "$slot" || continue
            destdir=$(_module_fonts_dir "$p" "$MODDIR")
            backupdir=$(_module_fonts_dir "$p" "$rb")
            dest="$destdir/$slot"
            saved="$backupdir/$slot"

            if [ "$had_old" = "1" ] && { [ -e "$saved" ] || [ -L "$saved" ]; }; then
                restore_needed=1
                if [ -e "$dest" ] || [ -L "$dest" ]; then
                    if [ -n "$new_hash" ] && [ "$new_hash" != "-" ] && [ -f "$dest" ]; then
                        current_hash=$(_hash_file "$dest")
                        if [ "$current_hash" = "$new_hash" ]; then
                            rm -f "$dest" 2>/dev/null
                        elif cmp -s "$dest" "$saved" 2>/dev/null; then
                            restore_needed=0
                        else
                            continue
                        fi
                    elif cmp -s "$dest" "$saved" 2>/dev/null; then
                        restore_needed=0
                    elif [ -L "$dest" ] && [ -L "$saved" ] && [ "$(readlink "$dest" 2>/dev/null)" = "$(readlink "$saved" 2>/dev/null)" ]; then
                        restore_needed=0
                    else
                        continue
                    fi
                fi
                if [ "$restore_needed" = "1" ]; then
                    mkdir -p "$destdir" 2>/dev/null
                    cp -a "$saved" "$dest" 2>/dev/null
                    [ -f "$dest" ] && [ ! -L "$dest" ] && _set_system_context "$dest"
                fi
            elif [ "$had_old" = "0" ] && [ -n "$new_hash" ] && [ "$new_hash" != "-" ] && [ -f "$dest" ] && [ ! -L "$dest" ]; then
                current_hash=$(_hash_file "$dest")
                [ "$current_hash" = "$new_hash" ] && rm -f "$dest" 2>/dev/null
            fi
        done < "$rb/.plan"
    else
        # Upgrade recovery for the legacy symlink-based transaction layout.
        for p in $LEGACY_PARTS; do
            old="$MODDIR/$p/fonts"
            [ -d "$old" ] || continue
            for f in "$old"/*.ttf "$old"/*.otf "$old"/*.ttc; do
                [ -L "$f" ] || continue
                target=$(readlink "$f" 2>/dev/null)
                case "$target" in "$FONTS"/*) rm -f "$f" 2>/dev/null ;; esac
            done
            saved="$rb/$p/fonts"
            [ -d "$saved" ] || continue
            mkdir -p "$old" 2>/dev/null
            for f in "$saved"/*.ttf "$saved"/*.otf "$saved"/*.ttc; do
                [ -L "$f" ] || continue
                base=$(basename "$f" 2>/dev/null)
                [ -n "$base" ] && cp -a "$f" "$old/$base" 2>/dev/null
            done
        done
    fi
    rm -rf "$rb" 2>/dev/null
}

_recover_backups() {
    for rb in "$MODDIR"/.rollback_*; do
        [ -d "$rb" ] || continue
        _restore_backup "$rb"
    done
}

_backup_one() {
    p="$1"; slot="$2"; new_hash="$3"; old_hash="$4"
    destdir=$(_module_fonts_dir "$p" "$MODDIR") || return 1
    backupdir=$(_module_fonts_dir "$p" "$backup") || return 1
    dest="$destdir/$slot"
    saved="$backupdir/$slot"
    had_old=0

    if [ -e "$dest" ] || [ -L "$dest" ]; then
        owned=0
        if [ -n "$old_hash" ]; then
            actual_hash=$(_hash_file "$dest")
            [ "$actual_hash" = "$old_hash" ] && owned=1
        fi
        if [ "$owned" = "0" ] && [ -L "$dest" ]; then
            target=$(readlink "$dest" 2>/dev/null)
            case "$target" in "$FONTS"/*) owned=1 ;; esac
        fi
        [ "$owned" = "1" ] || return 2
        mkdir -p "$backupdir" 2>/dev/null || return 1
        cp -a "$dest" "$saved" 2>/dev/null || return 1
        had_old=1
    fi
    printf '%s\t%s\t%s\t%s\n' "$p" "$slot" "$had_old" "$new_hash" >> "$backup/.plan"
}

_apply() {
    plan="$1"
    [ -f "$plan" ] || { echo '{"ok":false,"backend":"magic_mount","error":"计划文件不存在"}'; return 1; }

    _recover_backups
    rm -rf "$MODDIR"/.staging_* 2>/dev/null

    txn="mm-$(date '+%s')-$$"
    stage="$MODDIR/.staging_$txn"
    backup="$MODDIR/.rollback_$txn"
    mkdir -p "$stage" "$backup" 2>/dev/null || {
        rm -rf "$stage" "$backup" 2>/dev/null
        echo '{"ok":false,"backend":"magic_mount","error":"无法创建事务暂存目录"}'
        return 1
    }
    chmod 0700 "$stage" "$backup" 2>/dev/null
    : > "$stage/.plan"
    : > "$backup/.plan"

    n=0; skip=0
    while IFS="$TAB" read -r slot src part; do
        [ -n "$slot" ] && [ -n "$src" ] && [ -n "$part" ] || continue
        if ! _known_part "$part" || ! _safe_leaf "$slot" || ! _safe_leaf "$src"; then
            skip=$((skip + 1))
            continue
        fi
        source="$FONTS/$src"
        [ -f "$source" ] && [ ! -L "$source" ] && [ -s "$source" ] || {
            skip=$((skip + 1))
            continue
        }

        stagedir=$(_module_fonts_dir "$part" "$stage")
        mkdir -p "$stagedir" 2>/dev/null || {
            rm -rf "$stage" "$backup" 2>/dev/null
            echo '{"ok":false,"backend":"magic_mount","error":"无法创建分区暂存目录"}'
            return 1
        }
        staged="$stagedir/$slot"
        cp -p "$source" "$staged" 2>/dev/null || {
            rm -rf "$stage" "$backup" 2>/dev/null
            echo '{"ok":false,"backend":"magic_mount","error":"字体文件复制到暂存区失败"}'
            return 1
        }
        chmod 0644 "$staged" 2>/dev/null
        if ! _set_system_context "$staged"; then
            rm -rf "$stage" "$backup" 2>/dev/null
            echo '{"ok":false,"backend":"magic_mount","error":"无法将字体标记为 system_file，拒绝生成可能无法读取的挂载"}'
            return 1
        fi
        digest=$(_hash_file "$staged")
        [ -n "$digest" ] || {
            rm -rf "$stage" "$backup" 2>/dev/null
            echo '{"ok":false,"backend":"magic_mount","error":"无法计算字体校验值"}'
            return 1
        }
        printf '%s\t%s\t%s\t%s\n' "$part" "$slot" "$src" "$digest" >> "$stage/.plan"
        n=$((n + 1))
    done < "$plan"

    [ "$OMNI_TEST_KILL_STAGING" = "1" ] && kill -9 $$ 2>/dev/null
    if [ "$n" -eq 0 ]; then
        rm -rf "$stage" "$backup" 2>/dev/null
        printf '{"ok":false,"backend":"magic_mount","error":"没有可挂载的标准分区槽位","skipped":%d}\n' "$skip"
        return 1
    fi

    # Validate staged payload before touching the active overlay.
    broken=0
    while IFS="$TAB" read -r p slot src digest; do
        stagedir=$(_module_fonts_dir "$p" "$stage")
        staged="$stagedir/$slot"
        actual=$(_hash_file "$staged")
        if [ ! -f "$staged" ] || [ -L "$staged" ] || [ "$actual" != "$digest" ] || ! cmp -s "$staged" "$FONTS/$src" 2>/dev/null; then
            broken=$((broken + 1))
        fi
    done < "$stage/.plan"
    if [ "$broken" -gt 0 ]; then
        rm -rf "$stage" "$backup" 2>/dev/null
        printf '{"ok":false,"backend":"magic_mount","error":"暂存区字体校验失败","broken":%d}\n' "$broken"
        return 1
    fi

    # Back up all currently-owned slots, including slots removed by the new plan.
    if [ -f "$TXN" ]; then
        in_body=0
        while IFS="$TAB" read -r p slot src old_hash; do
            [ "$p" = "---" ] && { in_body=1; continue; }
            [ "$in_body" = "1" ] || continue
            [ -n "$p" ] && [ -n "$slot" ] || continue
            new_hash=$(_new_hash "$p" "$slot" "$stage/.plan")
            [ -n "$new_hash" ] || new_hash="-"
            old_hash=$(_txn_hash "$p" "$slot")
            _backup_one "$p" "$slot" "$new_hash" "$old_hash"
            rc=$?
            if [ "$rc" -ne 0 ]; then
                rm -rf "$stage" "$backup" 2>/dev/null
                echo '{"ok":false,"backend":"magic_mount","error":"旧字体槽位备份失败或目标被外部修改，未应用新计划"}'
                return 1
            fi
        done < "$TXN"
    fi

    # New slots not present in the old transaction may still be legacy links.
    while IFS="$TAB" read -r p slot src digest; do
        if ! _txn_has_slot "$p" "$slot" "$TXN"; then
            _backup_one "$p" "$slot" "$digest" ""
            rc=$?
            if [ "$rc" -ne 0 ]; then
                rm -rf "$stage" "$backup" 2>/dev/null
                echo '{"ok":false,"backend":"magic_mount","error":"目标槽位被其他文件或模块占用"}'
                return 1
            fi
        fi
    done < "$stage/.plan"

    # Migrate any legacy OmniFont-owned symlinks in the canonical module/system tree.
    for p in $PARTS; do
        olddir=$(_module_fonts_dir "$p" "$MODDIR")
        [ -d "$olddir" ] || continue
        for f in "$olddir"/*.ttf "$olddir"/*.otf "$olddir"/*.ttc; do
            [ -L "$f" ] || continue
            target=$(readlink "$f" 2>/dev/null)
            case "$target" in "$FONTS"/*) ;; *) continue ;; esac
            slot=$(basename "$f" 2>/dev/null)
            _backup_has_slot "$p" "$slot" "$backup/.plan" && continue
            _backup_one "$p" "$slot" "-" ""
            rc=$?
            if [ "$rc" -ne 0 ]; then
                rm -rf "$stage" "$backup" 2>/dev/null
                echo '{"ok":false,"backend":"magic_mount","error":"旧版字体软链迁移备份失败"}'
                return 1
            fi
        done
    done

    : > "$backup/.ready" || {
        rm -rf "$stage" "$backup" 2>/dev/null
        echo '{"ok":false,"backend":"magic_mount","error":"无法标记回滚事务"}'
        return 1
    }

    # Remove the previous owned set. A crash here is recoverable from backup/.plan.
    while IFS="$TAB" read -r p slot had_old new_hash; do
        [ "$had_old" = "1" ] || continue
        destdir=$(_module_fonts_dir "$p" "$MODDIR")
        dest="$destdir/$slot"
        saved_dir=$(_module_fonts_dir "$p" "$backup")
        saved="$saved_dir/$slot"
        if [ -e "$dest" ] || [ -L "$dest" ]; then
            if [ -e "$saved" ] || [ -L "$saved" ]; then
                if cmp -s "$dest" "$saved" 2>/dev/null || { [ -L "$dest" ] && [ -L "$saved" ] && [ "$(readlink "$dest" 2>/dev/null)" = "$(readlink "$saved" 2>/dev/null)" ]; }; then
                    rm -f "$dest" 2>/dev/null
                else
                    # For a physical old font, verify its recorded old hash before removal.
                    old_hash=$(_txn_hash "$p" "$slot")
                    current_hash=$(_hash_file "$dest")
                    [ -n "$old_hash" ] && [ "$current_hash" = "$old_hash" ] || {
                        _restore_backup "$backup"
                        rm -rf "$stage" 2>/dev/null
                        echo '{"ok":false,"backend":"magic_mount","error":"提交期间目标文件发生变化，已取消"}'
                        return 1
                    }
                    rm -f "$dest" 2>/dev/null
                fi
            fi
        fi
    done < "$backup/.plan"

    moved=0
    while IFS="$TAB" read -r p slot src digest; do
        stagedir=$(_module_fonts_dir "$p" "$stage")
        destdir=$(_module_fonts_dir "$p" "$MODDIR")
        mkdir -p "$destdir" 2>/dev/null
        dest="$destdir/$slot"
        if [ -e "$dest" ] || [ -L "$dest" ]; then
            _restore_backup "$backup"
            rm -rf "$stage" 2>/dev/null
            echo '{"ok":false,"backend":"magic_mount","error":"提交时目标槽位冲突，旧字体已恢复"}'
            return 1
        fi
        mv "$stagedir/$slot" "$dest" 2>/dev/null || {
            _restore_backup "$backup"
            rm -rf "$stage" 2>/dev/null
            echo '{"ok":false,"backend":"magic_mount","error":"字体文件提交失败，旧字体已恢复"}'
            return 1
        }
        moved=$((moved + 1))
    done < "$stage/.plan"

    [ "$OMNI_TEST_KILL_SWITCH" = "1" ] && kill -9 $$ 2>/dev/null
    [ "$OMNI_TEST_KILL_BEFORE_TXN" = "1" ] && kill -9 $$ 2>/dev/null

    mkdir -p "$CONFDIR" 2>/dev/null
    TXN_TMP="$TXN.tmp.$$"
    recorded=0
    if ! {
        echo "txn=$txn"
        echo "parts=$(awk -F '\t' '{if (!seen[$1]++) printf "%s%s", sep, $1; sep=" "}' "$stage/.plan")"
        echo "count=$n"
        echo "time=$(date '+%Y-%m-%d %H:%M:%S')"
        echo "---"
        while IFS="$TAB" read -r p slot src digest; do
            printf '%s\t%s\t%s\t%s\n' "$p" "$slot" "$src" "$digest"
            recorded=$((recorded + 1))
        done < "$stage/.plan"
    } > "$TXN_TMP" 2>/dev/null; then
        rm -f "$TXN_TMP" 2>/dev/null
        _restore_backup "$backup"
        rm -rf "$stage" 2>/dev/null
        echo '{"ok":false,"backend":"magic_mount","error":"事务记录写入失败，旧结构已恢复"}'
        return 1
    fi
    if [ "$recorded" -ne "$n" ] || ! mv -f "$TXN_TMP" "$TXN" 2>/dev/null; then
        rm -f "$TXN_TMP" 2>/dev/null
        _restore_backup "$backup"
        rm -rf "$stage" 2>/dev/null
        echo '{"ok":false,"backend":"magic_mount","error":"事务记录校验失败，旧结构已恢复"}'
        return 1
    fi

    rm -rf "$backup" "$stage" 2>/dev/null

    # Remove only obsolete legacy links from old non-system partition roots.
    for p in $LEGACY_PARTS; do
        old="$MODDIR/$p/fonts"
        [ -d "$old" ] || continue
        for f in "$old"/*.ttf "$old"/*.otf "$old"/*.ttc; do
            [ -L "$f" ] || continue
            target=$(readlink "$f" 2>/dev/null)
            case "$target" in "$FONTS"/*) rm -f "$f" 2>/dev/null ;; esac
        done
    done

    printf '{"ok":true,"backend":"magic_mount","txn":"%s","applied":%d,"skipped":%d}\n' "$txn" "$moved" "$skip"
}

_verify_payload() {
    [ -f "$TXN" ] || { echo '{"ok":false,"backend":"magic_mount","error":"无事务记录"}'; return 1; }
    total=0; bad=0; in_body=0; badlist=""
    while IFS="$TAB" read -r p slot src expected_hash; do
        [ "$p" = "---" ] && { in_body=1; continue; }
        [ "$in_body" = "1" ] || continue
        [ -n "$p" ] && [ -n "$slot" ] || continue
        total=$((total + 1))
        if ! _known_part "$p" || ! _safe_leaf "$slot"; then
            bad=$((bad + 1)); badlist="$badlist invalid:$p/$slot"; continue
        fi
        destdir=$(_module_fonts_dir "$p" "$MODDIR")
        f="$destdir/$slot"
        if [ -n "$expected_hash" ] && [ -n "$src" ]; then
            actual=$(_hash_file "$f")
            if [ ! -f "$f" ] || [ -L "$f" ] || [ "$actual" != "$expected_hash" ] || { [ -f "$FONTS/$src" ] && ! cmp -s "$f" "$FONTS/$src" 2>/dev/null; }; then
                bad=$((bad + 1)); badlist="$badlist $p/$slot"
            fi
        elif [ -L "$f" ]; then
            target=$(readlink -f "$f" 2>/dev/null)
            case "$target" in "$FONTS"/*) : ;; *) bad=$((bad + 1)); badlist="$badlist $p/$slot" ;; esac
        else
            bad=$((bad + 1)); badlist="$badlist $p/$slot"
        fi
    done < "$TXN"
    if [ "$total" -eq 0 ] || [ "$bad" -gt 0 ]; then
        printf '{"ok":false,"backend":"magic_mount","total":%d,"broken":%d,"brokenList":"%s"}\n' "$total" "$bad" "$(printf '%s' "$badlist" | sed 's/^ //')"
        return 1
    fi
    printf '{"ok":true,"backend":"magic_mount","total":%d,"verified":%d,"phase":"payload"}\n' "$total" "$total"
}

_verify() {
    payload=$(_verify_payload) || { printf '%s\n' "$payload"; return 1; }
    total=0; bad=0; in_body=0; badlist=""
    while IFS="$TAB" read -r p slot src expected_hash; do
        [ "$p" = "---" ] && { in_body=1; continue; }
        [ "$in_body" = "1" ] || continue
        [ -n "$p" ] && [ -n "$slot" ] || continue
        total=$((total + 1))
        module_dir=$(_module_fonts_dir "$p" "$MODDIR")
        view_dir=$(_system_fonts_dir "$p")
        module_file="$module_dir/$slot"
        live_file="$view_dir/$slot"
        if [ ! -f "$live_file" ] || ! cmp -s "$module_file" "$live_file" 2>/dev/null; then
            bad=$((bad + 1)); badlist="$badlist $p/$slot"
        fi
    done < "$TXN"
    if [ "$bad" -gt 0 ]; then
        printf '{"ok":false,"backend":"magic_mount","total":%d,"verified":%d,"broken":%d,"brokenList":"%s","phase":"live"}\n' "$total" "$((total - bad))" "$bad" "$(printf '%s' "$badlist" | sed 's/^ //')"
        return 1
    fi
    printf '{"ok":true,"backend":"magic_mount","total":%d,"verified":%d,"phase":"live"}\n' "$total" "$total"
}

_rollback() {
    n=0; bad=0; in_body=0
    if [ -f "$TXN" ]; then
        while IFS="$TAB" read -r p slot src expected_hash; do
            [ "$p" = "---" ] && { in_body=1; continue; }
            [ "$in_body" = "1" ] || continue
            [ -n "$p" ] && [ -n "$slot" ] || continue
            _known_part "$p" && _safe_leaf "$slot" || { bad=$((bad + 1)); continue; }
            destdir=$(_module_fonts_dir "$p" "$MODDIR")
            f="$destdir/$slot"
            if [ -f "$f" ] && [ ! -L "$f" ]; then
                actual=$(_hash_file "$f")
                if [ -n "$expected_hash" ] && [ "$actual" = "$expected_hash" ]; then
                    rm -f "$f" 2>/dev/null && n=$((n + 1))
                else
                    bad=$((bad + 1))
                fi
            elif [ -L "$f" ]; then
                target=$(readlink "$f" 2>/dev/null)
                case "$target" in "$FONTS"/*) rm -f "$f" 2>/dev/null && n=$((n + 1)) ;; *) bad=$((bad + 1)) ;; esac
            fi
        done < "$TXN"
        [ "$bad" -eq 0 ] && rm -f "$TXN" 2>/dev/null
    else
        for p in $PARTS; do
            d=$(_module_fonts_dir "$p" "$MODDIR")
            [ -d "$d" ] || continue
            for f in "$d"/*.ttf "$d"/*.otf "$d"/*.ttc; do
                [ -L "$f" ] || continue
                target=$(readlink "$f" 2>/dev/null)
                case "$target" in "$FONTS"/*) rm -f "$f" 2>/dev/null && n=$((n + 1)) ;; esac
            done
        done
        for p in $LEGACY_PARTS; do
            d="$MODDIR/$p/fonts"
            [ -d "$d" ] || continue
            for f in "$d"/*.ttf "$d"/*.otf "$d"/*.ttc; do
                [ -L "$f" ] || continue
                target=$(readlink "$f" 2>/dev/null)
                case "$target" in "$FONTS"/*) rm -f "$f" 2>/dev/null && n=$((n + 1)) ;; esac
            done
        done
    fi
    _recover_backups
    rm -rf "$MODDIR"/.staging_* 2>/dev/null
    for p in $PARTS; do
        d=$(_module_fonts_dir "$p" "$MODDIR")
        [ -d "$d" ] && rmdir "$d" 2>/dev/null
    done
    if [ "$bad" -gt 0 ]; then
        printf '{"ok":false,"backend":"magic_mount","rolledBack":false,"removed":%d,"preserved":%d}\n' "$n" "$bad"
        return 1
    fi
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
    apply) _apply "$2" ;;
    verify-payload) _verify_payload ;;
    verify) _verify ;;
    rollback) _rollback ;;
    status) _status ;;
    *) echo "用法: magic_mount.sh apply <plan>|verify-payload|verify|rollback|status" ;;
esac
