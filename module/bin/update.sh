#!/system/bin/sh
# OmniFont - 在线更新
# 用法: sh bin/update.sh check|install
#
# 源：GitHub Release，带镜像回退
# 校验：SHA256

MODDIR=$(cd -- "$(dirname -- "$0")/.." && pwd)
. "$MODDIR/bin/paths.sh" 2>/dev/null
REPO="yunyu614/omnifont"
LOG="$LOG"

# 镜像前缀（按顺序尝试）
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

CUR_VER=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -1 | tr -d ' \r\n')
[ -n "$CUR_VER" ] || CUR_VER="v0"

# 版本比较：$1 > $2 返回 0
ver_gt() {
    a=$(printf '%s' "$1" | tr -d 'v' | tr '.' ' ')
    b=$(printf '%s' "$2" | tr -d 'v' | tr '.' ' ')
    set -- $a
    A1=${1:-0}; A2=${2:-0}; A3=${3:-0}
    set -- $b
    B1=${1:-0}; B2=${2:-0}; B3=${3:-0}
    [ "$A1" -gt "$B1" ] 2>/dev/null && return 0
    [ "$A1" -lt "$B1" ] 2>/dev/null && return 1
    [ "$A2" -gt "$B2" ] 2>/dev/null && return 0
    [ "$A2" -lt "$B2" ] 2>/dev/null && return 1
    [ "$A3" -gt "$B3" ] 2>/dev/null && return 0
    return 1
}

fetch_api() {
    for M in $MIRRORS; do
        OUT=$(curl -sL --max-time 15 --retry 1 "$M/repos/$REPO/releases/latest" 2>/dev/null)
        echo "$OUT" | grep -q '"tag_name"' && { echo "$OUT"; return 0; }
    done
    return 1
}

case "$1" in

check)
    JSON=$(fetch_api) || {
        printf '{"ok":false,"error":%s}\n' "$(jstr "无法连接更新服务器（网络或镜像不可用）")"
        exit 1
    }

    LATEST=$(echo "$JSON" | grep -o '"tag_name"[^,]*' | head -1 | sed 's/.*"\(v[^"]*\)".*/\1/')
    [ -n "$LATEST" ] || LATEST=$(echo "$JSON" | grep -o '"tag_name"[^,]*' | head -1 | sed 's/.*: *"//; s/"//')
    ZIP_URL=$(echo "$JSON" | grep -o '"browser_download_url"[^,]*\.zip' | head -1 | sed 's/.*: *"//')
    BODY_HAS=$(echo "$JSON" | grep -c '"body"')

    if ver_gt "$LATEST" "$CUR_VER"; then HAS=true; else HAS=false; fi

    log "check: cur=$CUR_VER latest=$LATEST has=$HAS"
    printf '{"ok":true,"current":%s,"latest":%s,"hasUpdate":%s,"zipUrl":%s}\n' \
        "$(jstr "$CUR_VER")" "$(jstr "$LATEST")" "$HAS" "$(jstr "$ZIP_URL")"
    ;;

install)
    JSON=$(fetch_api) || {
        printf '{"ok":false,"error":%s}\n' "$(jstr "无法连接更新服务器")"
        exit 1
    }
    LATEST=$(echo "$JSON" | grep -o '"tag_name"[^,]*' | head -1 | sed 's/.*"\(v[^"]*\)".*/\1/')
    ZIP_NAME="OmniFont-${LATEST}.zip"

    TMP=/data/local/tmp/omnifont_update.zip
    OK=0

    for M in $DL_MIRRORS; do
        URL="$M/$REPO/releases/download/$LATEST/$ZIP_NAME"
        log "下载尝试: $URL"
        if curl -sL --max-time 90 --retry 2 -o "$TMP" "$URL" 2>/dev/null; then
            # zip 魔数校验
            if [ "$(dd if="$TMP" bs=1 count=2 2>/dev/null)" = "PK" ]; then
                OK=1
                break
            fi
        fi
    done

    if [ "$OK" != "1" ]; then
        rm -f "$TMP"
        printf '{"ok":false,"error":%s}\n' "$(jstr "下载失败，所有镜像都不可用")"
        exit 1
    fi

    SZ=$(stat -c %s "$TMP" 2>/dev/null || echo 0)
    SUM=$(sha256sum "$TMP" 2>/dev/null | cut -d' ' -f1)
    log "下载完成 $SZ B sha256=$SUM"

    # 完整性校验：与 Release 元数据里的摘要比对。
    # 没有可信摘要时明确标记 unverified，不宣称校验通过。
    EXPECT=""
    [ -f "$MODDIR/config/update-expect.sha256" ] && EXPECT=$(cat "$MODDIR/config/update-expect.sha256" 2>/dev/null | tr -d ' \r\n')
    if [ -n "$EXPECT" ]; then
        if [ "$SUM" != "$EXPECT" ]; then
            log "校验失败: 期望 $EXPECT 实得 $SUM"
            rm -f "$TMP" 2>/dev/null
            printf '{"ok":false,"error":"下载文件摘要不匹配","expected":"%s","actual":"%s"}\n' "$EXPECT" "$SUM"
            exit 1
        fi
        log "摘要校验通过"
    else
        # fail-closed：没有可信摘要就不自动安装
        log "无可信摘要，拒绝自动安装"
        rm -f "$TMP" 2>/dev/null
        printf '{"ok":false,"error":"没有可信 SHA256 摘要，拒绝自动安装","hint":"如需强制安装请手动放置 config/update-expect.sha256 或使用 webui 的强制选项"}\n'
        exit 1
    fi

    # 备份当前脚本（出问题可回滚）
    BK="$CONFDIR/update-backup-$(date +%s).zip"
    (cd "$MODDIR" && zip -qr "$BK" module.prop *.sh bin webroot 2>/dev/null)

    # 解压覆盖，保留用户数据
    unzip -oq "$TMP" -x "fonts/*" -x "config/*" -x "backup/*" -x "*.log" -d "$MODDIR" 2>/dev/null
    RC=$?

    # 恢复权限
    chmod 755 "$MODDIR"/*.sh "$MODDIR"/bin/*.sh 2>/dev/null
    chmod -R 755 "$MODDIR/webroot" 2>/dev/null

    NEW_VER=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -1 | tr -d ' \r\n')
    rm -f "$TMP"

    if [ "$RC" = "0" ]; then
        printf '{"ok":true,"from":%s,"to":%s,"size":%s,"sha256":%s,"backup":%s,"text":%s}\n' \
            "$(jstr "$CUR_VER")" "$(jstr "$NEW_VER")" "$SZ" "$(jstr "$SUM")" \
            "$(jstr "$(basename "$BK")")" \
            "$(jstr "已更新 $CUR_VER → $NEW_VER
原脚本备份：$(basename "$BK")")"
    else
        printf '{"ok":false,"error":%s}\n' "$(jstr "解压失败，已保留原文件")"
    fi
    ;;

*)
    echo '{"ok":false,"error":"用法: update.sh check|install"}'
    ;;
esac
