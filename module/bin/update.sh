#!/system/bin/sh
# OmniFont - 在线更新（事务式）
# 用法: sh bin/update.sh check|install|status|recover
#
# 流程：
#   check   → 查 Release 元数据
#   install → 下载 → SHA256 校验(fail-closed) → 解压到 staging → 校验 staging
#             → 备份全部程序文件 → 切换 → verify → 成功保留 / 失败完整恢复
#   status  → 查看最近一次更新记录
#   recover → 从最近一次更新备份恢复（手动兜底）
#
# 备份范围：module.prop + 全部 .sh + bin/ core/ engine/ font/ mount/ adapters/ webroot/
# 排除：fonts/ config/ backup/ safety/ *.log（用户数据与运行数据永不覆盖）

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
. "$MODDIR/bin/paths.sh" 2>/dev/null
REPO="yunyu614/omnifont"
LOG="${LOG:-$MODDIR/omnifont.log}"
TXN="$MODDIR/safety/update-txn"
PROG_DIRS="bin core engine font mount adapters webroot"

MIRRORS="
https://api.github.com
https://ghproxy.net/https://api.github.com
https://gh-proxy.com/https://api.github.com
"
DL_MIRRORS="
https://github.com
https://ghproxy.net/https://github.com
https://gh-proxy.com/https://github.com
"

esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
jstr() { printf '"%s"' "$(esc "$1")"; }
log() { echo "[$(date '+%H:%M:%S')] update: $*" >> "$LOG" 2>/dev/null; }
die() { printf '{"ok":false,"stage":"%s","error":%s}\n' "$1" "$(jstr "$2")"; exit 1; }

CUR_VER=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -1 | tr -d ' \r\n')
[ -n "$CUR_VER" ] || CUR_VER="v0"

ver_gt() {
    # 支持 v3.0.0 与 v3.0.0-r6 这类发布标签；同一基础版本比较 -rN。
    av=${1#v}; bv=${2#v}
    ar=0; br=0
    # rc/beta/alpha/preview 标签按 SemVer 预发布版本处理；比较基础版本号，
    # 防止较新的候选版被较低版本正式 Release 覆盖。
    apre=0; bpre=0
    case "$av" in
        *-rc.*|*-beta.*|*-alpha.*|*-preview.*) apre=1; av=${av%%-*} ;;
        *-r*) ar=${av##*-r}; av=${av%-r*} ;;
    esac
    case "$bv" in
        *-rc.*|*-beta.*|*-alpha.*|*-preview.*) bpre=1; bv=${bv%%-*} ;;
        *-r*) br=${bv##*-r}; bv=${bv%-r*} ;;
    esac
    oldifs=$IFS
    IFS=.
    set -- $av; a1=${1:-0}; a2=${2:-0}; a3=${3:-0}
    set -- $bv; b1=${1:-0}; b2=${2:-0}; b3=${3:-0}
    IFS=$oldifs
    case "$a1$a2$a3$ar$b1$b2$b3$br" in *[!0-9]*) return 1 ;; esac
    [ "$a1" -gt "$b1" ] 2>/dev/null && return 0
    [ "$a1" -lt "$b1" ] 2>/dev/null && return 1
    [ "$a2" -gt "$b2" ] 2>/dev/null && return 0
    [ "$a2" -lt "$b2" ] 2>/dev/null && return 1
    [ "$a3" -gt "$b3" ] 2>/dev/null && return 0
    [ "$a3" -lt "$b3" ] 2>/dev/null && return 1
    [ "$ar" -gt "$br" ] 2>/dev/null && return 0
    [ "$apre" -eq 1 ] && [ "$bpre" -eq 0 ] && return 1
    [ "$apre" -eq 0 ] && [ "$bpre" -eq 1 ] && return 0
    return 1
}

fetch_api() {
    for M in $MIRRORS; do
        OUT=$(curl -sL --max-time 15 --retry 1 "$M/repos/$REPO/releases/latest" 2>/dev/null)
        echo "$OUT" | grep -q '"tag_name"' && { echo "$OUT"; return 0; }
    done
    return 1
}

# 备份全部程序文件（含软链与权限），排除用户数据
_backup() {
    bk="$1"
    rm -rf "$bk" 2>/dev/null
    mkdir -p "$bk" 2>/dev/null || return 1
    cp -a "$MODDIR/module.prop" "$bk/" 2>/dev/null || return 1
    for d in $PROG_DIRS; do
        [ -d "$MODDIR/$d" ] || return 1
        cp -a "$MODDIR/$d" "$bk/" 2>/dev/null || return 1
    done
    for f in "$MODDIR"/*.sh; do
        [ -f "$f" ] || continue
        cp -a "$f" "$bk/" 2>/dev/null || return 1
    done
    # 清单：文件/软链 + 类型 + 权限 + 哈希
    (
        cd "$bk" || exit 1
        find . \( -type f -o -type l \) 2>/dev/null | sort | while IFS= read -r p; do
            if [ -L "$p" ]; then
                printf 'L %s -> %s\n' "$p" "$(readlink "$p" 2>/dev/null)"
            else
                printf 'F %s %s %s\n' "$p" "$(stat -c %a "$p" 2>/dev/null)" "$(sha256sum "$p" 2>/dev/null | cut -d' ' -f1)"
            fi
        done
    ) > "$bk/MANIFEST.txt" 2>/dev/null
    mkdir -p "$bk/safety" 2>/dev/null || return 1
    if [ -f "$MODDIR/safety/recover-update.sh" ]; then
        cp -p "$MODDIR/safety/recover-update.sh" "$bk/safety/" 2>/dev/null || return 1
    else
        : > "$bk/.no-recover-update"
    fi
    [ -s "$bk/module.prop" ] && [ -s "$bk/MANIFEST.txt" ]
}

# 从备份恢复全部程序文件
_restore_from() {
    bk="$1"
    [ -d "$bk" ] || return 1
    for d in $PROG_DIRS; do
        if [ -d "$bk/$d" ]; then
            rm -rf "$MODDIR/$d" 2>/dev/null
            cp -a "$bk/$d" "$MODDIR/" 2>/dev/null || return 1
        fi
    done
    [ -f "$bk/module.prop" ] && cp -f "$bk/module.prop" "$MODDIR/module.prop" 2>/dev/null || return 1
    for f in "$bk"/*.sh; do
        [ -f "$f" ] || continue
        [ "$(basename "$f")" = "post-fs-data.sh" ] && continue
        cp -f "$f" "$MODDIR/$(basename "$f")" 2>/dev/null || return 1
    done
    if [ -f "$bk/safety/recover-update.sh" ]; then
        cp -p "$bk/safety/recover-update.sh" "$MODDIR/safety/recover-update.sh.tmp" 2>/dev/null || return 1
        mv -f "$MODDIR/safety/recover-update.sh.tmp" "$MODDIR/safety/recover-update.sh" 2>/dev/null || return 1
    fi
    # 若旧版本没有恢复器，保留当前辅助脚本；旧 post-fs-data 不会调用它。
    if [ -f "$bk/post-fs-data.sh" ]; then
        cp -p "$bk/post-fs-data.sh" "$MODDIR/post-fs-data.sh.tmp" 2>/dev/null || return 1
        mv -f "$MODDIR/post-fs-data.sh.tmp" "$MODDIR/post-fs-data.sh" 2>/dev/null || return 1
    fi
    chmod 755 "$MODDIR"/*.sh "$MODDIR"/bin/*.sh 2>/dev/null
    [ -f "$MODDIR/module.prop" ]
}

# staging 结构校验
_validate_stage() {
    st="$1"
    problems=""
    [ -f "$st/module.prop" ] || problems="$problems module.prop;"
    [ -s "$st/safety/recover-update.sh" ] || problems="$problems safety/recover-update.sh;"
    for f in customize.sh post-fs-data.sh post-mount.sh service.sh uninstall.sh; do
        [ -s "$st/$f" ] || problems="$problems $f;"
    done
    for d in bin core engine font mount adapters webroot; do
        [ -d "$st/$d" ] || problems="$problems $d/;"
    done
    [ -f "$st/bin/omni.sh" ] || problems="$problems bin/omni.sh;"
    [ -f "$st/engine/boot-guard.sh" ] || problems="$problems engine/boot-guard.sh;"
    [ -d "$st/mount/backend" ] || problems="$problems mount/backend/;"
    [ -d "$st/mount/core" ] || problems="$problems mount/core/;"
    [ -d "$st/adapters/managers" ] || problems="$problems adapters/managers/;"
    [ -d "$st/adapters/roms" ] || problems="$problems adapters/roms/;"
    [ -f "$st/webroot/index.html" ] || problems="$problems webroot/index.html;"
    [ -f "$st/webroot/app.js" ] || problems="$problems webroot/app.js;"
    # 所有程序脚本语法自检，不只检查根目录与 bin/。
    for f in "$st"/*.sh "$st"/bin/*.sh "$st"/core/*.sh "$st"/engine/*.sh \
             "$st"/font/*.sh "$st"/mount/backend/*.sh "$st"/mount/core/*.sh \
             "$st"/adapters/managers/*.sh "$st"/adapters/roms/*.sh "$st"/safety/*.sh; do
        [ -f "$f" ] || continue
        sh -n "$f" 2>/dev/null || problems="$problems syntax:$(basename "$f");"
    done
    [ -z "$problems" ]
}

case "$1" in

check)
    JSON=$(fetch_api) || die "check" "无法连接更新服务器（网络或镜像不可用）"
    LATEST=$(echo "$JSON" | grep -o '"tag_name"[^,]*' | head -1 | sed 's/.*"\(v[^"]*\)".*/\1/')
    [ -n "$LATEST" ] || LATEST=$(echo "$JSON" | grep -o '"tag_name"[^,]*' | head -1 | sed 's/.*: *"//; s/"//')
    ZIP_URL=$(echo "$JSON" | grep -o '"browser_download_url"[^,]*\.zip' | head -1 | sed 's/.*: *"//')
    if ver_gt "$LATEST" "$CUR_VER"; then HAS=true; else HAS=false; fi
    log "check: cur=$CUR_VER latest=$LATEST has=$HAS"
    printf '{"ok":true,"current":%s,"latest":%s,"hasUpdate":%s,"zipUrl":%s}\n' \
        "$(jstr "$CUR_VER")" "$(jstr "$LATEST")" "$HAS" "$(jstr "$ZIP_URL")"
    ;;

install)
    JSON=$(fetch_api) || die "fetch" "无法连接更新服务器"
    LATEST=$(echo "$JSON" | grep -o '"tag_name"[^,]*' | head -1 | sed 's/.*"\(v[^"]*\)".*/\1/')
    [ -n "$LATEST" ] || die "release" "更新源没有返回有效版本号"
    if ver_gt "$CUR_VER" "$LATEST"; then
        die "downgrade" "当前版本 $CUR_VER 高于最新正式版 $LATEST，已阻止降级安装"
    fi
    ZIP_NAME="OmniFont-${LATEST}.zip"

    TMP=/data/local/tmp/omnifont_update.zip
    STAGE=/data/local/tmp/omnifont_stage
    rm -f "$TMP" 2>/dev/null; rm -rf "$STAGE" 2>/dev/null

    # ---- 1. 下载 ----
    OK=0
    for M in $DL_MIRRORS; do
        URL="$M/$REPO/releases/download/$LATEST/$ZIP_NAME"
        log "下载尝试: $URL"
        if curl -sL --max-time 90 --retry 2 -o "$TMP" "$URL" 2>/dev/null; then
            if [ "$(dd if="$TMP" bs=1 count=2 2>/dev/null)" = "PK" ]; then OK=1; break; fi
        fi
    done
    [ "$OK" = "1" ] || { rm -f "$TMP" 2>/dev/null; die "download" "下载失败，所有镜像都不可用"; }

    SZ=$(stat -c %s "$TMP" 2>/dev/null || echo 0)
    [ "$SZ" -gt 1024 ] 2>/dev/null || { rm -f "$TMP" 2>/dev/null; die "download" "下载文件过小（${SZ}B），疑似损坏"; }

    SUM=$(sha256sum "$TMP" 2>/dev/null | cut -d' ' -f1)
    log "下载完成 $SZ B sha256=$SUM"

    # ---- 2. 摘要校验（fail-closed）----
    EXPECT=""
    [ -f "$MODDIR/config/update-expect.sha256" ] && EXPECT=$(cat "$MODDIR/config/update-expect.sha256" 2>/dev/null | tr -d ' \r\n')
    [ -n "$EXPECT" ] || die "verify" "没有可信 SHA256 摘要，拒绝自动安装（请在 config/update-expect.sha256 放入官方摘要）"
    [ "$SUM" = "$EXPECT" ] || die "verify" "下载文件摘要不匹配（期望 $EXPECT 实得 $SUM）"
    log "摘要校验通过"

    # ---- 2b. 签名校验（设备有 openssl 时强制；无则明确标记不可用）----
    SIGNATURE_STATE="unavailable"
    PUB="$MODDIR/config/update-pubkey.pem"
    if [ -f "$PUB" ] && command -v openssl >/dev/null 2>&1; then
        SIG_TMP="${TMP}.sig"
        SIG_OK=0
        for M in $DL_MIRRORS; do
            SU="$M/$REPO/releases/download/$LATEST/${ZIP_NAME}.sig"
            if curl -sL --max-time 30 -o "$SIG_TMP" "$SU" 2>/dev/null && [ -s "$SIG_TMP" ]; then
                if openssl pkeyutl -verify -pubin -inkey "$PUB" -rawin -in "$TMP" -sigfile "$SIG_TMP" >/dev/null 2>&1; then
                    SIG_OK=1; break
                fi
            fi
        done
        rm -f "$SIG_TMP" 2>/dev/null
        if [ "$SIG_OK" = "1" ]; then
            SIGNATURE_STATE="verified"
            log "签名校验通过"
        else
            SIGNATURE_STATE="invalid"
            log "签名校验失败，拒绝安装"
            rm -f "$TMP" 2>/dev/null
            die "signature" "签名校验失败：公钥不匹配或签名文件缺失/损坏"
        fi
    else
        log "签名校验不可用（设备无 openssl 或无公钥），仅依赖 SHA256"
    fi

    # ---- 3. 解压到 staging ----
    mkdir -p "$STAGE" 2>/dev/null || die "staging" "无法创建暂存目录"
    unzip -q "$TMP" -d "$STAGE" 2>/dev/null || { rm -rf "$STAGE" 2>/dev/null; die "staging" "ZIP 解压失败"; }

    # ---- 4. 校验 staging ----
    _validate_stage "$STAGE" || { rm -rf "$STAGE" 2>/dev/null; die "validate" "暂存区结构校验失败，拒绝切换"; }
    NEW_VER=$(sed -n 's/^version=//p' "$STAGE/module.prop" 2>/dev/null | head -1 | tr -d ' \r\n')
    log "staging 校验通过 version=$NEW_VER"

    # ---- 5. 备份当前全部程序 ----
    TS=$(date +%s)
    BK="$MODDIR/safety/update-backup-$TS"
    _backup "$BK" || { rm -rf "$STAGE" 2>/dev/null; die "backup" "备份当前程序失败，拒绝更新"; }
    log "已备份到 $BK"

    # 先原子安装不参与在线更新替换的恢复器，再原子更新 post-fs-data 入口。
    # 这样从写入 switching 标记开始，下一次开机一定有独立恢复代码可执行。
    mkdir -p "$MODDIR/safety" 2>/dev/null
    cp -p "$STAGE/safety/recover-update.sh" "$MODDIR/safety/recover-update.sh.tmp" 2>/dev/null &&
        chmod 755 "$MODDIR/safety/recover-update.sh.tmp" 2>/dev/null &&
        mv -f "$MODDIR/safety/recover-update.sh.tmp" "$MODDIR/safety/recover-update.sh" 2>/dev/null ||
        { _restore_from "$BK"; die "recovery" "无法安装独立更新恢复器"; }
    cp -p "$STAGE/post-fs-data.sh" "$MODDIR/post-fs-data.sh.tmp" 2>/dev/null &&
        chmod 755 "$MODDIR/post-fs-data.sh.tmp" 2>/dev/null &&
        mv -f "$MODDIR/post-fs-data.sh.tmp" "$MODDIR/post-fs-data.sh" 2>/dev/null ||
        { _restore_from "$BK"; die "recovery" "无法原子更新 post-fs-data 恢复入口"; }

    # 写事务记录（切换前）；写入失败则不开始切换。
    printf 'phase=switching\nbackup=%s\nfrom=%s\nto=%s\nsha256=%s\ntime=%s\n' \
        "$BK" "$CUR_VER" "$NEW_VER" "$SUM" "$(date '+%Y-%m-%d %H:%M:%S')" > "$TXN.tmp" 2>/dev/null &&
        mv -f "$TXN.tmp" "$TXN" 2>/dev/null ||
        { _restore_from "$BK"; die "transaction" "无法写入更新事务记录"; }

    # ---- 6. 切换（mv 交换，同一分区 O(1)，比 rm -rf + cp -a 快且中断点更少）----
    # staging 在 /data/local/tmp，与 $MODDIR 同分区 → mv 是重命名，不是拷贝
    SW_OK=1
    MOVED=""
    for d in $PROG_DIRS; do
        [ -d "$STAGE/$d" ] || continue
        if [ -d "$MODDIR/$d" ]; then
            mv "$MODDIR/$d" "$MODDIR/.old-$d" 2>/dev/null || { SW_OK=0; break; }
            MOVED="$MOVED $d"
        fi
        if mv "$STAGE/$d" "$MODDIR/$d" 2>/dev/null; then
            :
        else
            SW_OK=0; break
        fi
    done
    if [ "$SW_OK" = "1" ]; then
        [ -f "$STAGE/module.prop" ] && { cp -f "$STAGE/module.prop" "$MODDIR/module.prop" 2>/dev/null || SW_OK=0; }
    fi
    if [ "$SW_OK" = "1" ]; then
        for f in "$STAGE"/*.sh; do
            [ -f "$f" ] || continue
            [ "$(basename "$f")" = "post-fs-data.sh" ] && continue
            base=$(basename "$f")
            cp -p "$f" "$MODDIR/.$base.tmp" 2>/dev/null &&
                mv -f "$MODDIR/.$base.tmp" "$MODDIR/$base" 2>/dev/null || SW_OK=0
        done
    fi

    # ---- 7. verify ----
    V_VER=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -1 | tr -d ' \r\n')
    if [ "$SW_OK" != "1" ] || [ -z "$V_VER" ] || [ ! -d "$MODDIR/core" ] || [ ! -d "$MODDIR/engine" ]; then
        log "切换失败，开始恢复"
        _restore_from "$BK"
        for d in $PROG_DIRS; do
            rm -rf "$MODDIR/.old-$d" 2>/dev/null
        done
        printf 'phase=failed\nbackup=%s\nfrom=%s\nto=%s\ntime=%s\n' "$BK" "$CUR_VER" "$NEW_VER" "$(date '+%Y-%m-%d %H:%M:%S')" > "$TXN" 2>/dev/null
        rm -rf "$STAGE" 2>/dev/null; rm -f "$TMP" 2>/dev/null
        die "switch" "切换失败，已从备份恢复原程序（备份保留在 $(basename "$BK")）"
    fi

    chmod 755 "$MODDIR"/*.sh "$MODDIR"/bin/*.sh 2>/dev/null
    chmod -R 755 "$MODDIR/webroot" 2>/dev/null

    printf 'phase=committed\nbackup=%s\nfrom=%s\nto=%s\nsha256=%s\ntime=%s\n' \
        "$BK" "$CUR_VER" "$V_VER" "$SUM" "$(date '+%Y-%m-%d %H:%M:%S')" > "$TXN" 2>/dev/null

    # 切换成功：清掉交换留下的旧目录
    for d in $PROG_DIRS; do
        rm -rf "$MODDIR/.old-$d" 2>/dev/null
    done
    rm -rf "$STAGE" 2>/dev/null; rm -f "$TMP" 2>/dev/null
    log "更新完成 $CUR_VER -> $V_VER"

    printf '{"ok":true,"from":%s,"to":%s,"size":%s,"sha256":%s,"signature":%s,"backup":%s,"verified":true,"text":%s}\n' \
        "$(jstr "$CUR_VER")" "$(jstr "$V_VER")" "$SZ" "$(jstr "$SUM")" \
        "$(jstr "$SIGNATURE_STATE")" "$(jstr "$(basename "$BK")")" \
        "$(jstr "已更新 $CUR_VER → $V_VER，校验通过（签名: $SIGNATURE_STATE）。备份：$(basename "$BK")")"
    ;;

status)
    if [ -f "$TXN" ]; then
        sed -n '1,6p' "$TXN" 2>/dev/null
        printf '{"ok":true}\n'
    else
        printf '{"ok":true,"txn":null}\n'
    fi
    ;;

recover)
    BK=$(sed -n 's/^backup=//p' "$TXN" 2>/dev/null | head -1)
    [ -n "$BK" ] && [ -d "$BK" ] || die "recover" "没有可用的更新备份"
    _restore_from "$BK" || die "recover" "恢复失败"
    printf '{"ok":true,"restored":%s}\n' "$(jstr "$(basename "$BK")")"
    ;;

*)
    echo '{"ok":false,"error":"用法: update.sh check|install|status|recover"}'
    ;;
esac
