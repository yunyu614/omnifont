#!/system/bin/sh
# OmniFont Mount Backend - HyperOS/MIUI 主题字体链
#
# 原理：
#   SystemUI 读 /data/system/fonts/theme_webview/Roboto-Regular.ttf
#   → 我们把它指向 /data/system/theme/fonts/Roboto-Regular.ttf
#   → 再把用户字体复制到该路径
#
# 为什么复制而不是 bind：
#   bind 的源在 /data/adb/modules（adb_data_file 域），SystemUI 读会被 SELinux 拒。
#   复制进 theme_data_file 目录后权限域天然正确。
#
# 接口：apply / verify / rollback

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/../.." 2>/dev/null && pwd)}
FONTS="$MODDIR/fonts"
CONFDIR="$MODDIR/config"
. "$MODDIR/bin/lib-sfnt.sh" 2>/dev/null

BACKUP=${OMNI_THEME_BACKUP:-$MODDIR/backup/theme-orig}
THEME_DIR=${OMNI_THEME_DIR:-/data/system/theme/fonts}
TARGET=${OMNI_THEME_TARGET:-$THEME_DIR/Roboto-Regular.ttf}
WEBVIEW=${OMNI_THEME_WEBVIEW:-/data/system/fonts/theme_webview/Roboto-Regular.ttf}

_hash_file() {
    [ -f "$1" ] || return 1
    command -v sha256sum >/dev/null 2>&1 || return 1
    h=$(sha256sum "$1" 2>/dev/null | awk 'NR==1 {print $1}')
    [ "${#h}" -eq 64 ] || return 1
    printf '%s' "$h"
}

_backup_valid() {
    [ -f "$BACKUP/meta.txt" ] || return 1
    schema=$(sed -n 's/^schema=//p' "$BACKUP/meta.txt" | head -1)
    t=$(sed -n 's/^target_type=//p' "$BACKUP/meta.txt" | head -1)
    w=$(sed -n 's/^webview_type=//p' "$BACKUP/meta.txt" | head -1)
    case "$t" in
        file)
            [ -f "$BACKUP/Roboto-Regular.ttf" ] || return 1
            expected=$(sed -n 's/^target_sha256=//p' "$BACKUP/meta.txt" | head -1)
            actual=$(_hash_file "$BACKUP/Roboto-Regular.ttf") || return 1
            [ -n "$expected" ] && [ "$actual" = "$expected" ] || return 1 ;;
        link)
            if [ ! -s "$BACKUP/target-link.txt" ]; then
                legacy_link=$(sed -n 's/^target_link=//p' "$BACKUP/meta.txt" | head -1)
                [ "$schema" != "omnifont.theme-backup.v2" ] && [ -n "$legacy_link" ] || return 1
            fi ;;
        none) ;;
        *) return 1 ;;
    esac
    case "$w" in
        file)
            [ -f "$BACKUP/webview-file.bak" ] || return 1
            expected=$(sed -n 's/^webview_sha256=//p' "$BACKUP/meta.txt" | head -1)
            actual=$(_hash_file "$BACKUP/webview-file.bak") || return 1
            if [ -n "$expected" ]; then
                [ "$actual" = "$expected" ] || return 1
            else
                [ "$schema" != "omnifont.theme-backup.v2" ] || return 1
            fi ;;
        link) [ -s "$BACKUP/webview-link.txt" ] || return 1 ;;
        none) ;;
        *) return 1 ;;
    esac
    return 0
}

_backup_once() {
    # 已有备份必须通过完整性校验；损坏备份绝不继续覆盖。
    if [ -f "$BACKUP/meta.txt" ]; then
        _backup_valid && return 0
        return 1
    fi

    stage="$BACKUP.tmp.$$"
    rm -rf "$stage" 2>/dev/null
    mkdir -p "$stage" 2>/dev/null || return 1

    target_type=none target_hash="" target_link=""
    if [ -L "$TARGET" ]; then
        target_type=link
        target_link=$(readlink "$TARGET" 2>/dev/null) || { rm -rf "$stage"; return 1; }
        [ -n "$target_link" ] || { rm -rf "$stage"; return 1; }
        printf '%s' "$target_link" > "$stage/target-link.txt" || { rm -rf "$stage"; return 1; }
    elif [ -f "$TARGET" ]; then
        target_type=file
        cp -p "$TARGET" "$stage/Roboto-Regular.ttf" 2>/dev/null || { rm -rf "$stage"; return 1; }
        target_hash=$(_hash_file "$stage/Roboto-Regular.ttf") || { rm -rf "$stage"; return 1; }
    fi

    webview_type=none webview_hash="" webview_link=""
    if [ -L "$WEBVIEW" ]; then
        webview_type=link
        webview_link=$(readlink "$WEBVIEW" 2>/dev/null) || { rm -rf "$stage"; return 1; }
        [ -n "$webview_link" ] || { rm -rf "$stage"; return 1; }
        printf '%s' "$webview_link" > "$stage/webview-link.txt" || { rm -rf "$stage"; return 1; }
    elif [ -f "$WEBVIEW" ]; then
        webview_type=file
        cp -p "$WEBVIEW" "$stage/webview-file.bak" 2>/dev/null || { rm -rf "$stage"; return 1; }
        webview_hash=$(_hash_file "$stage/webview-file.bak") || { rm -rf "$stage"; return 1; }
    fi

    {
        echo "schema=omnifont.theme-backup.v2"
        echo "target_type=$target_type"
        echo "target_perm=$(stat -c '%a' "$TARGET" 2>/dev/null || echo '')"
        echo "target_uid=$(stat -c '%u' "$TARGET" 2>/dev/null || echo '')"
        echo "target_gid=$(stat -c '%g' "$TARGET" 2>/dev/null || echo '')"
        echo "target_context=$(ls -Z "$TARGET" 2>/dev/null | awk '$1 ~ /^[A-Za-z0-9_]+:[A-Za-z0-9_]+:[A-Za-z0-9_]+:/ {print $1}')"
        echo "target_sha256=$target_hash"
        echo "target_link=$target_link"
        echo "webview_type=$webview_type"
        echo "webview_link=$webview_link"
        echo "webview_sha256=$webview_hash"
        echo "created_by=omnifont"
        echo "version=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -1)"
        echo "time=$(date '+%Y-%m-%d %H:%M:%S')"
    } > "$stage/meta.txt" 2>/dev/null || { rm -rf "$stage"; return 1; }

    # 完整性校验通过后才原子发布备份目录。
    old="$BACKUP.incomplete.$$"
    if [ -e "$BACKUP" ]; then
        mv "$BACKUP" "$old" 2>/dev/null || { rm -rf "$stage"; return 1; }
    fi
    if ! mv "$stage" "$BACKUP" 2>/dev/null; then
        [ -e "$old" ] && mv "$old" "$BACKUP" 2>/dev/null
        rm -rf "$stage"
        return 1
    fi
    rm -rf "$old" 2>/dev/null
    _backup_valid || return 1
    return 0
}

_apply() {
    src="$1"
    [ -n "$src" ] || { echo '{"ok":false,"backend":"theme_copy","error":"缺少源字体"}'; return 1; }
    [ -f "$FONTS/$src" ] || { echo '{"ok":false,"backend":"theme_copy","error":"源字体不存在"}'; return 1; }

    mkdir -p "$THEME_DIR" "$CONFDIR" 2>/dev/null

    # 【fail-closed】改任何东西之前先备份原始主题字体
    _backup_once || { echo '{"ok":false,"backend":"theme_copy","error":"备份原始主题字体失败，拒绝修改"}'; return 1; }

    # TTC 不能直接按单个 SFNT 解析。主题后端是单文件入口，因此明确提取
    # TTC 第 0 面作为常规字重；其余面不拼接进同一个 Roboto 槽位。
    if is_ttc "$FONTS/$src"; then
        EX=$(sh "$MODDIR/bin/ttc.sh" first "$FONTS/$src" 0 "$TARGET.tmp" 2>/dev/null)
        [ -s "$TARGET.tmp" ] || {
            rm -f "$TARGET.tmp" 2>/dev/null
            printf '{"ok":false,"backend":"theme_copy","error":"TTC 第 0 面提取失败","detail":%s}\n' \
                "$(sh "$MODDIR/core/jstr.sh" "$EX" 2>/dev/null)"
            return 1
        }
    else
        if ! cp -f "$FONTS/$src" "$TARGET.tmp" 2>/dev/null; then
            echo '{"ok":false,"backend":"theme_copy","error":"复制失败"}'; return 1
        fi
    fi

    # 【关键】HyperOS / MIUI 的 fonts.xml 用 postScriptName 匹配字体：
    #   <font weight="100" postScriptName="MiSansVF">MiSansVF_Overlay.ttf
    # 把任意字体文件替换进去后，如果字体内部 PostScript 名不是 MiSansVF，
    # minikin 不认它是这个家族的成员，系统继续用回退字体 ——
    # 表现为「挂载成功、verify 通过，但字体没变」。
    # 因此复制后必须改内部名称。
    # 改名失败必须中止：否则文件虽然被替换，系统按 MiSansVF
    # PostScript 名匹配不到时仍会回退到默认字体，造成假成功。
    if [ ! -f "$MODDIR/font/rename.sh" ]; then
        rm -f "$TARGET.tmp" 2>/dev/null
        echo '{"ok":false,"backend":"theme_copy","error":"缺少字体名称改写引擎，已拒绝应用"}'; return 1
    fi
    RJ=$(MODDIR="$MODDIR" sh "$MODDIR/font/rename.sh" "$TARGET.tmp" "MiSansVF" 2>/dev/null)
    case "$RJ" in
        *'"ok":true'*) ;;
        *)
            rm -f "$TARGET.tmp" 2>/dev/null
            printf '{"ok":false,"backend":"theme_copy","error":"字体 PostScript 名称改写失败","detail":%s}\n' \
                "$(sh "$MODDIR/core/jstr.sh" "$RJ" 2>/dev/null)"
            return 1
            ;;
    esac
    # 独立复核 nameID=6，不能只相信子脚本的成功标志。
    POST=$(name_field "$TARGET.tmp" 6 2>/dev/null)
    [ "$POST" = "MiSansVF" ] || {
        rm -f "$TARGET.tmp" 2>/dev/null
        echo '{"ok":false,"backend":"theme_copy","error":"PostScript 名称复核失败，已拒绝应用"}'; return 1
    }
    # 独立 TTF/OTF 改名只改表字符串，文件长度必须保持不变；
    # TTC 已提取为单个 face，输出长度本来就不等于整个集合文件。
    if ! is_ttc "$FONTS/$src"; then
        S1=$(stat -c %s "$FONTS/$src" 2>/dev/null || echo -1)
        S2=$(stat -c %s "$TARGET.tmp" 2>/dev/null || echo -2)
        if [ "$S1" != "$S2" ]; then
            rm -f "$TARGET.tmp" 2>/dev/null
            echo '{"ok":false,"backend":"theme_copy","error":"字体改写长度异常"}'; return 1
        fi
    fi
    [ -s "$TARGET.tmp" ] || {
        rm -f "$TARGET.tmp" 2>/dev/null
        echo '{"ok":false,"backend":"theme_copy","error":"处理后的字体文件为空"}'; return 1
    }
    applied_hash=$(_hash_file "$TARGET.tmp") || {
        rm -f "$TARGET.tmp" 2>/dev/null
        echo '{"ok":false,"backend":"theme_copy","error":"无法计算应用字体指纹"}'; return 1;
    }
    printf '%s' "$applied_hash" > "$BACKUP/applied.sha256.tmp" 2>/dev/null &&
        mv -f "$BACKUP/applied.sha256.tmp" "$BACKUP/applied.sha256" 2>/dev/null || {
            rm -f "$TARGET.tmp" "$BACKUP/applied.sha256.tmp" 2>/dev/null
            echo '{"ok":false,"backend":"theme_copy","error":"无法记录事务指纹，拒绝替换"}'; return 1;
        }
    mv -f "$TARGET.tmp" "$TARGET" 2>/dev/null || {
        rm -f "$BACKUP/applied.sha256" 2>/dev/null
        echo '{"ok":false,"backend":"theme_copy","error":"替换失败"}'; return 1;
    }

    # 在同目录创建临时软链，再原子替换，避免先删除原链后创建失败导致丢失。
    webview_dir=$(dirname "$WEBVIEW")
    [ -d "$webview_dir" ] || {
        _rollback >/dev/null 2>&1
        echo '{"ok":false,"backend":"theme_copy","error":"WebView 字体目录不存在，已尝试恢复"}'; return 1
    }
    webview_tmp="$WEBVIEW.omnifont.$$"
    rm -f "$webview_tmp" 2>/dev/null
    if ! ln -s "$TARGET" "$webview_tmp" 2>/dev/null ||
       ! mv -f "$webview_tmp" "$WEBVIEW" 2>/dev/null; then
        rm -f "$webview_tmp" 2>/dev/null
        _rollback >/dev/null 2>&1
        echo '{"ok":false,"backend":"theme_copy","error":"WebView 字体链接原子替换失败，已尝试恢复"}'; return 1
    fi

    # 应用后立即走同一套 verify 逻辑，确保返回成功前目标与字体链均有效。
    V=$(_verify)
    case "$V" in
        *'"ok":true'*) ;;
        *)
            _rollback >/dev/null 2>&1
            printf '{"ok":false,"backend":"theme_copy","error":"应用后校验失败，已尝试恢复","detail":%s}\n' \
                "$(sh "$MODDIR/core/jstr.sh" "$V" 2>/dev/null)"
            return 1
            ;;
    esac

    printf '{"ok":true,"backend":"theme_copy","applied":"%s","target":"%s"}\n' "$src" "$TARGET"
}

_verify() {
    ok=1
    [ -s "$TARGET" ] || ok=0
    [ -L "$WEBVIEW" ] || ok=0
    if [ "$ok" = "1" ]; then
        cur=$(readlink "$WEBVIEW" 2>/dev/null)
        [ "$cur" = "$TARGET" ] || ok=0
    fi
    # 仅有文件和软链并不代表 Android 能按目标家族加载字体。
    # HyperOS/MIUI 目标槽位要求 PostScript name=MiSansVF。
    payload_state="legacy-untracked"
    if [ "$ok" = "1" ] && [ -f "$BACKUP/applied.sha256" ]; then
        expected=$(cat "$BACKUP/applied.sha256" 2>/dev/null)
        actual=$(_hash_file "$TARGET" 2>/dev/null)
        if [ -n "$expected" ] && [ "$actual" = "$expected" ]; then
            payload_state="sha256-verified"
        else
            ok=0
        fi
    fi
    if [ "$ok" = "1" ]; then
        . "$MODDIR/bin/lib-sfnt.sh" 2>/dev/null
        psname=$(name_field "$TARGET" 6 2>/dev/null)
        [ "$psname" = "MiSansVF" ] || ok=0
    fi
    if [ "$ok" = "1" ]; then
        printf '{"ok":true,"backend":"theme_copy","size":%s,"postscript":"MiSansVF","payload":"%s","webview":"%s"}\n' \
            "$(stat -c %s "$TARGET" 2>/dev/null || echo 0)" "$payload_state" "$cur"
    else
        echo '{"ok":false,"backend":"theme_copy","error":"目标文件、PostScript 名称或 WebView 链校验失败"}'
    fi
}

_rollback() {
    problems=""
    restored="unchanged"
    [ -f "$TARGET.tmp" ] && rm -f "$TARGET.tmp" 2>/dev/null
    if [ ! -f "$BACKUP/meta.txt" ]; then
        echo '{"ok":true,"backend":"theme_copy","restored":"unknown","note":"无备份记录，未修改系统主题文件"}'
        return 0
    fi
    _backup_valid || {
        echo '{"ok":false,"backend":"theme_copy","error":"备份完整性校验失败，拒绝恢复"}'
        return 1
    }
    applied_hash=""
    [ -f "$BACKUP/applied.sha256" ] && applied_hash=$(cat "$BACKUP/applied.sha256" 2>/dev/null)
    current_hash=""
    [ -f "$TARGET" ] && current_hash=$(_hash_file "$TARGET" 2>/dev/null)
    ttype=$(sed -n 's/^target_type=//p' "$BACKUP/meta.txt" | head -1)
    already_original=0
    case "$ttype" in
        file)
            original_hash=$(sed -n 's/^target_sha256=//p' "$BACKUP/meta.txt" | head -1)
            [ -n "$original_hash" ] && [ "$current_hash" = "$original_hash" ] && already_original=1 ;;
        link)
            original_link=$(cat "$BACKUP/target-link.txt" 2>/dev/null)
            [ -n "$original_link" ] || original_link=$(sed -n 's/^target_link=//p' "$BACKUP/meta.txt" | head -1)
            [ -n "$original_link" ] && [ "$(readlink "$TARGET" 2>/dev/null)" = "$original_link" ] && already_original=1 ;;
        none)
            [ ! -e "$TARGET" ] && [ ! -L "$TARGET" ] && already_original=1 ;;
    esac
    if [ "$already_original" = "1" ]; then
        restored=already-restored
    elif [ -n "$applied_hash" ] && [ "$current_hash" = "$applied_hash" ]; then
        case "$ttype" in
            file)
                cp -p "$BACKUP/Roboto-Regular.ttf" "$TARGET.restore.$$" 2>/dev/null &&
                    mv -f "$TARGET.restore.$$" "$TARGET" 2>/dev/null || problems="$problems target-file-restore-failed;"
                p=$(sed -n 's/^target_perm=//p' "$BACKUP/meta.txt" | head -1)
                u=$(sed -n 's/^target_uid=//p' "$BACKUP/meta.txt" | head -1)
                g=$(sed -n 's/^target_gid=//p' "$BACKUP/meta.txt" | head -1)
                if [ -n "$p" ]; then
                    chmod "$p" "$TARGET" 2>/dev/null || problems="$problems target-mode-restore-failed;"
                fi
                if [ -n "$u" ] && [ -n "$g" ]; then
                    chown "$u:$g" "$TARGET" 2>/dev/null || problems="$problems target-owner-restore-failed;"
                fi
                c=$(sed -n 's/^target_context=//p' "$BACKUP/meta.txt" | head -1)
                if [ -n "$c" ]; then
                    if command -v chcon >/dev/null 2>&1; then
                        chcon "$c" "$TARGET" 2>/dev/null || problems="$problems target-context-restore-failed;"
                    else
                        problems="$problems target-context-restore-unavailable;"
                    fi
                fi
                [ -z "$problems" ] && restored=file ;;
            link)
                lk=$(cat "$BACKUP/target-link.txt" 2>/dev/null)
                [ -n "$lk" ] || lk=$(sed -n 's/^target_link=//p' "$BACKUP/meta.txt" | head -1)
                if [ -n "$lk" ] && ln -sfn "$lk" "$TARGET" 2>/dev/null; then restored=link
                else problems="$problems target-link-restore-failed;"; fi ;;
            none)
                if rm -f "$TARGET" 2>/dev/null; then restored=absent
                else problems="$problems target-remove-failed;"; fi ;;
            *) problems="$problems invalid-target-type;" ;;
        esac
    elif [ -n "$applied_hash" ]; then
        problems="$problems target-changed-after-apply-not-overwritten;"
    else
        restored=not-applied
    fi
    webview_current=$(readlink "$WEBVIEW" 2>/dev/null)
    if [ "$webview_current" = "$TARGET" ]; then
        wtype=$(sed -n 's/^webview_type=//p' "$BACKUP/meta.txt" | head -1)
        case "$wtype" in
            link)
                orig=$(cat "$BACKUP/webview-link.txt" 2>/dev/null)
                if [ -n "$orig" ] && ln -sfn "$orig" "$WEBVIEW" 2>/dev/null; then :
                else problems="$problems webview-link-restore-failed;"; fi ;;
            file)
                rm -f "$WEBVIEW" 2>/dev/null
                cp -p "$BACKUP/webview-file.bak" "$WEBVIEW" 2>/dev/null || problems="$problems webview-file-restore-failed;" ;;
            none)
                rm -f "$WEBVIEW" 2>/dev/null || problems="$problems webview-remove-failed;" ;;
            *) problems="$problems invalid-webview-type;" ;;
        esac
    fi
    # Do not report rollback success merely because cp/ln/rm returned zero.
    # Re-read the resulting objects and compare them with the immutable snapshot.
    case "$ttype" in
        file)
            expected=$(sed -n 's/^target_sha256=//p' "$BACKUP/meta.txt" | head -1)
            actual=$(_hash_file "$TARGET" 2>/dev/null)
            [ -n "$expected" ] && [ "$actual" = "$expected" ] ||
                problems="$problems target-restore-verification-failed;"
            ;;
        link)
            expected_link=$(cat "$BACKUP/target-link.txt" 2>/dev/null)
            [ -n "$expected_link" ] || expected_link=$(sed -n 's/^target_link=//p' "$BACKUP/meta.txt" | head -1)
            actual_link=$(readlink "$TARGET" 2>/dev/null)
            [ -n "$expected_link" ] && [ "$actual_link" = "$expected_link" ] ||
                problems="$problems target-link-verification-failed;"
            ;;
        none)
            if [ -e "$TARGET" ] || [ -L "$TARGET" ]; then
                problems="$problems target-absence-verification-failed;"
            fi
            ;;
        *) problems="$problems invalid-target-type;" ;;
    esac

    # Verify the original WebView object too, including the case where it was
    # already untouched and therefore did not need a restore operation.
    wtype=$(sed -n 's/^webview_type=//p' "$BACKUP/meta.txt" | head -1)
    case "$wtype" in
        link)
            expected_link=$(cat "$BACKUP/webview-link.txt" 2>/dev/null)
            actual_link=$(readlink "$WEBVIEW" 2>/dev/null)
            [ -n "$expected_link" ] && [ "$actual_link" = "$expected_link" ] ||
                problems="$problems webview-link-verification-failed;"
            ;;
        file)
            expected=$(sed -n 's/^webview_sha256=//p' "$BACKUP/meta.txt" | head -1)
            actual=$(_hash_file "$WEBVIEW" 2>/dev/null)
            [ -n "$expected" ] && [ "$actual" = "$expected" ] ||
                problems="$problems webview-file-verification-failed;"
            ;;
        none)
            if [ -e "$WEBVIEW" ] || [ -L "$WEBVIEW" ]; then
                problems="$problems webview-absence-verification-failed;"
            fi
            ;;
        *) problems="$problems invalid-webview-type;" ;;
    esac

    if [ -n "$problems" ]; then
        printf '{"ok":false,"backend":"theme_copy","restored":"%s","problems":"%s"}\n' "$restored" "$problems"
        return 1
    fi
    printf '{"ok":true,"backend":"theme_copy","restored":"%s","verified":true}\n' "$restored"
    return 0
}
_backup_status() {
    if [ ! -f "$BACKUP/meta.txt" ]; then
        echo '{"ok":true,"hasBackup":false,"valid":false}'
        return 0
    fi
    if ! _backup_valid; then
        echo '{"ok":false,"hasBackup":true,"valid":false,"error":"backup-integrity-failed"}'
        return 1
    fi
    ttype=$(sed -n 's/^target_type=//p' "$BACKUP/meta.txt" 2>/dev/null)
    hasfile=0; [ -f "$BACKUP/Roboto-Regular.ttf" ] && hasfile=1
    printf '{"ok":true,"hasBackup":true,"valid":true,"targetType":"%s","hasFile":%s,"dir":"%s"}\n' \
        "${ttype:-unknown}" "$hasfile" "$BACKUP"
}

case "$1" in
    apply)          _apply "$2" ;;
    verify)         _verify ;;
    rollback)       _rollback ;;
    backup)         _backup_once && echo '{"ok":true,"backend":"theme_copy","backup":"verified"}' || { echo '{"ok":false,"backend":"theme_copy","error":"backup failed"}'; exit 1; } ;;
    backup-status)  _backup_status ;;
    *)        echo "用法: theme_copy.sh apply <font>|verify|rollback|backup|backup-status" ;;
esac
