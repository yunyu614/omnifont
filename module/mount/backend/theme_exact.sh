#!/system/bin/sh
# HyperOS/MIUI 主题字体精确替换后端（K100PM 认证路径）。
#
# 与旧 theme_copy 的区别：
#   - 只改一个已捕获的主题字体文件，不创建/改写 WebView 链接；
#   - 写入前必须已有通过完整性校验的原始备份，且当前文件与备份一致；
#   - 候选字体 SHA-256 必须出现在 config/theme-exact.allowed 中（离线认证后写入）；
#   - 同目录临时文件 + 完整元数据 + 原子 rename + 目录 sync；
#   - 回退只恢复哈希仍等于本次写入值的文件，不覆盖第三方修改。
#
# 接口：capture | certify <hash> | allowed | status | apply <字体> | rollback | verify

MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/../.." 2>/dev/null && pwd)}
CONFDIR="${OMNI_CONFIG_DIR:-$MODDIR/config}"
FONTS="$MODDIR/fonts"
BACKUP=${OMNI_THEME_BACKUP:-$MODDIR/backup/theme-orig}
THEME_DIR=${OMNI_THEME_DIR:-/data/system/theme/fonts}
TARGET=${OMNI_THEME_TARGET:-$THEME_DIR/Roboto-Regular.ttf}
WEBVIEW=${OMNI_THEME_WEBVIEW:-/data/system/fonts/theme_webview/Roboto-Regular.ttf}
BASELINE="$CONFDIR/theme-exact.baseline"
ALLOWED="$CONFDIR/theme-exact.allowed"
APPLIED="$BACKUP/applied.sha256"
J() { sh "$MODDIR/core/jstr.sh" "$1" 2>/dev/null || printf '""'; }
sha() { row=$(sha256sum "$1" 2>/dev/null) || return 1; case "$row" in ???????????????*) ;; *) return 1 ;; esac; v=${row%% *}; [ "${#v}" -eq 64 ] || return 1; case "$v" in *[!0-9a-f]*) return 1 ;; esac; printf '%s' "$v"; }
meta() { printf '%s:%s:%s:%s' "$(stat -c '%a' "$1")" "$(stat -c '%u' "$1")" "$(stat -c '%g' "$1")" "$(stat -c '%h' "$1")"; }
label_of() { ls -Zd "$1" 2>/dev/null | awk 'NR==1 {print $1}' | sed 's/ \/.*$//'; }
fail() { printf '{"ok":false,"backend":"theme_exact","code":"%s","error":%s}\n' "$1" "$(J "$2")"; return 1; }

# 记录原始基线：哈希 + 权限/属主/硬链接数 + SELinux 标签 + WebView 链接目标。
_capture() {
    from_backup=0; [ "${1:-}" = "--from-backup" ] && from_backup=1
    [ -f "$TARGET" ] && [ ! -L "$TARGET" ] || { fail BASELINE_MISSING '主题字体不是普通文件，拒绝记录基线'; return 1; }
    [ -L "$WEBVIEW" ] || { fail WEBVIEW_NOT_LINK 'WebView 字体不是软链；本后端不改写它，需人工确认'; return 1; }
    link=$(readlink "$WEBVIEW" 2>/dev/null) || { fail WEBVIEW_NOT_LINK '无法读取 WebView 链接'; return 1; }
    if [ "$from_backup" = 1 ]; then
        # 目标当前可能已是替换后的字体：基线字节与元数据来自已校验的原始备份。
        [ -f "$BACKUP/meta.txt" ] && [ -f "$BACKUP/Roboto-Regular.ttf" ] || { fail NO_BACKUP '没有可用的原始备份'; return 1; }
        h=$(sha "$BACKUP/Roboto-Regular.ttf") || { fail HASH_UNAVAILABLE '无法读取备份哈希'; return 1; }
        [ "$(sed -n 's/^target_sha256=//p' "$BACKUP/meta.txt" | head -1)" = "$h" ] || { fail BACKUP_INVALID '备份与记录哈希不符'; return 1; }
        bp=$(sed -n 's/^target_perm=//p' "$BACKUP/meta.txt" | head -1)
        bu=$(sed -n 's/^target_uid=//p' "$BACKUP/meta.txt" | head -1)
        bg=$(sed -n 's/^target_gid=//p' "$BACKUP/meta.txt" | head -1)
        bl=$(sed -n 's/^target_context=//p' "$BACKUP/meta.txt" | head -1)
        [ -n "$bu" ] && [ -n "$bg" ] && [ -n "$bp" ] && [ -n "$bl" ] || { fail BACKUP_METADATA '备份缺少权限、属主或标签记录'; return 1; }
        stored_meta="$bp:$bu:$bg:1"
        stored_label=$bl
    else
        h=$(sha "$TARGET") || { fail HASH_UNAVAILABLE '无法读取主题字体哈希'; return 1; }
        stored_meta=$(meta "$TARGET"); stored_label=$(label_of "$TARGET")
    fi
    mkdir -p "$CONFDIR" 2>/dev/null || { fail CONFIG_DIR '无法创建配置目录'; return 1; }
    tmp="$BASELINE.tmp.$$"
    {
        printf 'schema=omnifont.theme-exact.v1\n'
        printf 'target=%s\n' "$TARGET"
        printf 'sha256=%s\n' "$h"
        printf 'metadata=%s\n' "$stored_meta"
        printf 'label=%s\n' "$stored_label"
        printf 'source=%s\n' "$([ "$from_backup" = 1 ] && echo backup || echo live)"
        printf 'webview=%s\n' "$WEBVIEW"
        printf 'webview_link=%s\n' "$link"
    } > "$tmp" 2>/dev/null || { rm -f "$tmp"; fail BASELINE_WRITE '无法写入基线文件'; return 1; }
    mv -f "$tmp" "$BASELINE" 2>/dev/null || { rm -f "$tmp"; fail BASELINE_WRITE '无法发布基线文件'; return 1; }
    printf '{"ok":true,"backend":"theme_exact","baseline":%s,"sha256":%s,"label":%s}\n' \
        "$(J "$TARGET")" "$(J "$h")" "$(J "$stored_label")"
}

_base_field() { sed -n "s/^$1=//p" "$BASELINE" 2>/dev/null | head -1; }
# 基线“记录”是否可信：与当前目标字节无关，只校验记录、备份与元数据来源。
_record_valid() {
    [ -f "$BASELINE" ] && [ ! -L "$BASELINE" ] || return 1
    [ "$(_base_field schema)" = omnifont.theme-exact.v1 ] || return 1
    [ "$(_base_field target)" = "$TARGET" ] || return 1
    [ "$(_base_field webview)" = "$WEBVIEW" ] || return 1
    base=$(_base_field sha256); [ "${#base}" -eq 64 ] || return 1
    [ -n "$(_base_field label)" ] || return 1
    [ "$(readlink "$WEBVIEW" 2>/dev/null)" = "$(_base_field webview_link)" ] || return 1
    [ -f "$BACKUP/meta.txt" ] && [ -f "$BACKUP/Roboto-Regular.ttf" ] || return 1
    bh=$(sha "$BACKUP/Roboto-Regular.ttf") || return 1
    [ "$bh" = "$base" ] || return 1
    [ "$(sed -n 's/^target_sha256=//p' "$BACKUP/meta.txt" | head -1)" = "$base" ] || return 1
}

# 主题字体现状是否仍是基线（字节、元数据、SELinux 标签、WebView 链接）。
_at_baseline() {
    _record_valid || return 1
    [ "$(sha "$TARGET")" = "$(_base_field sha256)" ] || return 1
    [ "$(meta "$TARGET")" = "$(_base_field metadata)" ] || return 1
    [ "$(label_of "$TARGET")" = "$(_base_field label)" ] || return 1
}

_allowed_has() {
    [ -f "$ALLOWED" ] && [ ! -L "$ALLOWED" ] || return 1
    awk -v h="$1" '$1==h && length($1)==64 && $1 !~ /[^0-9a-f]/ {found=1} END {exit !found}' "$ALLOWED" 2>/dev/null
}

# 字符覆盖门禁：只放行覆盖完整的字体（缺字字体会满屏方块）。
# 与 unicode 的区间统计不同，engine.sh uro 只统计真正映射到非 0 glyph 的码位。
_gate() {
    gsrc=$1
    greport=$(sh "$MODDIR/font/engine.sh" uro "$gsrc" 2>/dev/null) || return 2
    guro=$(printf '%s' "$greport" | sed -n 's/.*"uro":{"mapped":\([0-9][0-9]*\).*/\1/p')
    glat=$(printf '%s' "$greport" | sed -n 's/.*"latin":{"mapped":\([0-9][0-9]*\).*/\1/p')
    gpun=$(printf '%s' "$greport" | sed -n 's/.*"punct":{"mapped":\([0-9][0-9]*\).*/\1/p')
    [ -n "$guro" ] && [ -n "$glat" ] && [ -n "$gpun" ] || return 2
    GATE_TEXT="汉字 $guro/20992、英文 $glat/95、标点 $gpun/20"
    [ "$guro" -ge 19943 ] && [ "$glat" -ge 90 ] && [ "$gpun" -ge 18 ]
}

_certify() {
    h="$1"
    [ "${#h}" -eq 64 ] || { fail INVALID_HASH '需要 64 位十六进制 SHA-256'; return 1; }
    case "$h" in *[!0-9a-f]*) fail INVALID_HASH '需要 64 位十六进制 SHA-256'; return 1 ;; esac
    mkdir -p "$CONFDIR" 2>/dev/null || { fail CONFIG_DIR '无法创建配置目录'; return 1; }
    _allowed_has "$h" || printf '%s\n' "$h" >> "$ALLOWED"
    sync 2>/dev/null || true
    printf '{"ok":true,"backend":"theme_exact","certified":%s}\n' "$(J "$h")"
}

# 接管现有替换状态：当前目标字节必须确实是该候选，且候选已认证。
_adopt() {
    name="$1"
    case "$name" in ''|.|..|*/*) fail BAD_FONT '需要 fonts/ 目录内的字体文件名'; return 1 ;; esac
    src="$FONTS/$name"
    [ -f "$src" ] && [ ! -L "$src" ] || { fail FONT_MISSING '候选字体不存在'; return 1; }
    _record_valid || { fail BASELINE_INVALID '基线记录或备份校验失败'; return 1; }
    cand=$(sha "$src") || { fail HASH_UNAVAILABLE '无法读取候选哈希'; return 1; }
    [ "$(sha "$TARGET")" = "$cand" ] || { fail NOT_APPLIED '当前主题字体不是该候选，无法接管'; return 1; }
    _allowed_has "$cand" || { fail FONT_NOT_CERTIFIED '候选字体未通过离线认证'; return 1; }
    [ "$(meta "$TARGET")" = "$(_base_field metadata)" ] && [ "$(label_of "$TARGET")" = "$(_base_field label)" ] ||
        { fail METADATA '当前字体权限、属主或标签与基线不符'; return 1; }
    printf '%s' "$cand" > "$APPLIED" 2>/dev/null || { fail RECORD '无法记录接管状态'; return 1; }
    printf '{"ok":true,"backend":"theme_exact","adopted":%s,"sha256":%s}\n' "$(J "$name")" "$(J "$cand")"
}

_status() {
    cur=""; bound=0; extra=""
    cur=$(sha "$TARGET") || cur=""
    if _record_valid; then bound=1; else extra=$(_base_field sha256); fi
    app=""; [ -f "$APPLIED" ] && app=$(cat "$APPLIED" 2>/dev/null)
    state=unknown
    if [ "$bound" = 1 ]; then
        if [ -n "$app" ] && [ "$cur" = "$app" ]; then state=applied
        elif [ "$cur" = "$(_base_field sha256)" ]; then state=baseline
        else state=foreign-modified; fi
    else
        state=baseline-invalid
    fi
    printf '{"ok":true,"backend":"theme_exact","state":"%s","current":%s,"baselineSha256":%s,"appliedSha256":%s,"target":%s,"webview":%s}\n' \
        "$state" "$(J "$cur")" "$(J "${extra:-$(_base_field sha256)}")" "$(J "$app")" "$(J "$TARGET")" "$(J "$(readlink "$WEBVIEW" 2>/dev/null)")"
}

_apply() {
    name="$1"
    case "$name" in ''|.|..|*/*) fail BAD_FONT '需要 fonts/ 目录内的字体文件名'; return 1 ;; esac
    src="$FONTS/$name"
    [ -f "$src" ] && [ ! -L "$src" ] || { fail FONT_MISSING '候选字体不存在或不是普通文件'; return 1; }
    _record_valid || { fail BASELINE_INVALID '基线记录或原始备份校验失败，拒绝写入'; return 1; }
    cand=$(sha "$src") || { fail HASH_UNAVAILABLE '无法读取候选字体哈希'; return 1; }
    base=$(_base_field sha256)
    [ "$cand" != "$base" ] || { fail ALREADY_BASELINE '候选与原字体相同'; return 1; }
    if ! _allowed_has "$cand"; then
        _gate "$src" || {
            fail COVERAGE "字体覆盖不足（${GATE_TEXT:-无法读取 cmap}），要求汉字≥19943、英文≥90、标点≥18；换上去会缺字乱码"
            return 1
        }
        _certify "$cand" >/dev/null || { fail CERTIFY '无法记录覆盖认证结果'; return 1; }
    fi
    fmt=$(sh "$MODDIR/font/engine.sh" format "$src" 2>/dev/null)
    case "$fmt" in TTF|OTF) ;; *) fail FONT_FORMAT '候选字体格式无效或为字体集合'; return 1 ;; esac
    sh "$MODDIR/font/engine.sh" validate "$src" >/dev/null 2>&1 || { fail FONT_STRUCTURE '候选字体结构校验失败'; return 1; }
    cur=$(sha "$TARGET") || cur=""
    prev=""; [ -f "$APPLIED" ] && prev=$(cat "$APPLIED" 2>/dev/null)
    if [ "$cur" != "$base" ]; then
        [ -n "$prev" ] && [ "$cur" = "$prev" ] ||
            { fail TARGET_CHANGED '主题字体既不是基线也不是本模块写入的字节，拒绝覆盖'; return 1; }
    fi
    lock="$THEME_DIR/.omnifont-theme-exact-lock"
    mkdir "$lock" 2>/dev/null || { fail BUSY '另一个主题字体写入正在进行'; return 1; }
    tmp=""
    trap '[ -z "$tmp" ] || rm -f "$tmp"; rmdir "$lock" 2>/dev/null' EXIT
    trap 'exit 1' HUP INT TERM
    tmp=$(mktemp "$THEME_DIR/.omnifont-exact.XXXXXX") || { fail TEMP_FILE '无法创建临时文件'; return 1; }
    cp "$src" "$tmp" || { fail COPY '复制候选字体失败'; return 1; }
    [ "$(sha "$tmp")" = "$cand" ] || { fail COPY_VERIFY '临时文件字节与候选不符'; return 1; }
    p=$(sed -n 's/^target_perm=//p' "$BACKUP/meta.txt" | head -1)
    u=$(sed -n 's/^target_uid=//p' "$BACKUP/meta.txt" | head -1)
    g=$(sed -n 's/^target_gid=//p' "$BACKUP/meta.txt" | head -1)
    c=$(_base_field label)
    [ -n "$u" ] && [ -n "$g" ] && chown "$u:$g" "$tmp" || { fail OWNER '无法设置属主'; return 1; }
    [ -n "$p" ] && chmod "$p" "$tmp" || { fail MODE '无法设置权限'; return 1; }
    command -v chcon >/dev/null 2>&1 && [ -n "$c" ] && chcon "$c" "$tmp" 2>/dev/null || { fail LABEL '无法设置 SELinux 标签'; return 1; }
    [ "$(label_of "$tmp")" = "$c" ] || { fail LABEL_VERIFY '临时文件 SELinux 标签不符'; return 1; }
    sync "$tmp" 2>/dev/null || { fail SYNC '临时文件同步失败'; return 1; }
    [ "$(sha "$TARGET")" = "$cur" ] || { fail TARGET_CHANGED '写入前目标被改动'; return 1; }
    mv -T "$tmp" "$TARGET" </dev/null || { fail RENAME '原子替换失败'; return 1; }
    tmp=""
    sync "$THEME_DIR" 2>/dev/null || { printf '%s' "$cand" > "$APPLIED"; fail SYNC_DIR '替换已发生但目录同步失败，需重启后核对'; return 1; }
    printf '%s' "$cand" > "$APPLIED" 2>/dev/null || { fail RECORD '已替换但无法记录事务指纹'; return 1; }
    printf '%s' "__boot__" > /dev/null
    printf '{"ok":true,"backend":"theme_exact","stage":"awaiting-reboot","applied":%s,"sha256":%s,"font":%s,"target":%s}\n' \
        "$(J "$name")" "$(J "$cand")" "$(J "$name")" "$(J "$TARGET")"
}

_rollback() {
    _record_valid || {
        # 基线不成立时仍允许恢复，只要备份自身可校验且当前文件等于已记录指纹。
        [ -f "$BACKUP/meta.txt" ] && [ -f "$BACKUP/Roboto-Regular.ttf" ] || { fail NO_BACKUP '没有可用的原始备份'; return 1; }
        [ "$(sed -n 's/^target_sha256=//p' "$BACKUP/meta.txt" | head -1)" = "$(sha "$BACKUP/Roboto-Regular.ttf")" ] || { fail BACKUP_INVALID '备份完整性校验失败'; return 1; }
    }
    base=$(sha "$BACKUP/Roboto-Regular.ttf") || { fail NO_BACKUP '无法读取原始备份'; return 1; }
    cur=$(sha "$TARGET") || cur=""
    app=""; [ -f "$APPLIED" ] && app=$(cat "$APPLIED" 2>/dev/null)
    if [ "$cur" = "$base" ]; then
        printf '{"ok":true,"backend":"theme_exact","restored":"already-baseline","sha256":%s}\n' "$(J "$base")"
        return 0
    fi
    [ -n "$app" ] && [ "$cur" = "$app" ] || { fail TARGET_FOREIGN '当前主题字体不是本次写入的字节，拒绝覆盖'; return 1; }
    lock="$THEME_DIR/.omnifont-theme-exact-lock"
    mkdir "$lock" 2>/dev/null || { fail BUSY '另一个主题字体写入正在进行'; return 1; }
    tmp=""
    trap '[ -z "$tmp" ] || rm -f "$tmp"; rmdir "$lock" 2>/dev/null' EXIT
    trap 'exit 1' HUP INT TERM
    tmp=$(mktemp "$THEME_DIR/.omnifont-restore.XXXXXX") || { fail TEMP_FILE '无法创建临时文件'; return 1; }
    cp "$BACKUP/Roboto-Regular.ttf" "$tmp" || { fail COPY '复制备份失败'; return 1; }
    [ "$(sha "$tmp")" = "$base" ] || { fail COPY_VERIFY '临时文件与备份不符'; return 1; }
    p=$(sed -n 's/^target_perm=//p' "$BACKUP/meta.txt" | head -1)
    u=$(sed -n 's/^target_uid=//p' "$BACKUP/meta.txt" | head -1)
    g=$(sed -n 's/^target_gid=//p' "$BACKUP/meta.txt" | head -1)
    [ -n "$u" ] && [ -n "$g" ] && chown "$u:$g" "$tmp" || { fail OWNER '无法设置属主'; return 1; }
    [ -n "$p" ] && chmod "$p" "$tmp" || { fail MODE '无法设置权限'; return 1; }
    if [ -f "$BASELINE" ]; then
        c=$(_base_field label)
    else
        c=$(sed -n 's/^target_context=//p' "$BACKUP/meta.txt" | head -1)
    fi
    command -v chcon >/dev/null 2>&1 && [ -n "$c" ] && chcon "$c" "$tmp" 2>/dev/null || { fail LABEL '无法恢复 SELinux 标签'; return 1; }
    sync "$tmp" 2>/dev/null || { fail SYNC '临时文件同步失败'; return 1; }
    mv -T "$tmp" "$TARGET" </dev/null || { fail RENAME '原子回退失败'; return 1; }
    tmp=""
    sync "$THEME_DIR" 2>/dev/null || true
    printf '{"ok":true,"backend":"theme_exact","stage":"awaiting-reboot","restored":"baseline","sha256":%s}\n' "$(J "$base")"
}

_verify() {
    base=""; [ -f "$BACKUP/Roboto-Regular.ttf" ] && base=$(sha "$BACKUP/Roboto-Regular.ttf")
    cur=$(sha "$TARGET") || cur=""
    app=""; [ -f "$APPLIED" ] && app=$(cat "$APPLIED" 2>/dev/null)
    meta_now=$(meta "$TARGET" 2>/dev/null)
    label_now=$(label_of "$TARGET" 2>/dev/null)
    want_meta=$(_base_field metadata); want_label=$(_base_field label)
    if [ -n "$app" ] && [ "$cur" = "$app" ] && [ "$meta_now" = "$want_meta" ] && [ "$label_now" = "$want_label" ]; then
        printf '{"ok":true,"backend":"theme_exact","state":"applied","sha256":%s,"size":%s,"payload":"sha256-verified","metadata":"matched"}\n' "$(J "$cur")" "$(stat -c %s "$TARGET" 2>/dev/null || echo 0)"
    elif [ -n "$base" ] && [ "$cur" = "$base" ]; then
        printf '{"ok":true,"backend":"theme_exact","state":"baseline","sha256":%s,"size":%s,"payload":"sha256-verified"}\n' "$(J "$cur")" "$(stat -c %s "$TARGET" 2>/dev/null || echo 0)"
    else
        fail VERIFY_FAILED '主题字体既不是基线也不在已记录指纹内，或元数据不符'
    fi
}

case "${1:-}" in
    capture)   _capture "${2:-}" ;;
    certify)   _certify "${2:-}" ;;
    allowed)   [ -f "$ALLOWED" ] && cat "$ALLOWED" && exit 0; printf ''; exit 0 ;;
    status)    _status ;;
    apply)     _apply "${2:-}" ;;
    adopt)     _adopt "${2:-}" ;;
    rollback|restore) _rollback ;;
    verify)    _verify ;;
    *) printf '%s\n' '用法: theme_exact.sh capture [--from-backup]|certify <sha256>|allowed|status|apply <字体>|adopt <字体>|rollback|verify' >&2; exit 2 ;;
esac
