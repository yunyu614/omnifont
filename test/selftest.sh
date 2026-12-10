#!/system/bin/sh
# OmniFont - 自测脚本
#
# 用法：sh test/selftest.sh
#
# 在能读到 /system/fonts 的环境（含 proot 容器）里跑，检查：
#   语法 / JSON 合法性 / 缓存一致性 / 幂等性 / 分类准确性 / adapter 有效性
#
# 不依赖 /data 写权限，不修改任何系统文件。

ROOT=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
MOD="$ROOT/module"
[ -d "$MOD" ] || { echo "找不到 module/"; exit 1; }
export MODDIR="$MOD"

PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); printf '  \033[32m✓\033[0m %s\n' "$1"; }
bad()  { FAIL=$((FAIL+1)); printf '  \033[31m✗\033[0m %s\n' "$1"; }
sect() { printf '\n\033[1m%s\033[0m\n' "$1"; }

# ---------- 1. 语法 ----------
sect "语法检查"
_syn_bad=0
for f in $(find "$MOD" -name '*.sh' 2>/dev/null | sort); do
    [ -f "$f" ] || continue
    sh -n "$f" 2>/dev/null || { bad "语法错误: ${f#$ROOT/}"; _syn_bad=1; }
done
[ "$_syn_bad" = "0" ] && ok "全部脚本语法通过"

# ---------- 2. JSON 合法性 ----------
sect "JSON 输出"
HAVE_PY=0
command -v python3 >/dev/null 2>&1 && HAVE_PY=1

_json_ok() {
    name="$1"; shift
    out=$("$@" 2>/dev/null)
    [ -n "$out" ] || { bad "$name 无输出"; return; }
    if [ "$HAVE_PY" = "1" ]; then
        printf '%s' "$out" | python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null \
            && ok "$name" || bad "$name JSON 非法"
    else
        # 无 python 时做粗检：首尾字符
        case "$out" in
            \{*\}|\[*\]) ok "$name（粗检）" ;;
            *) bad "$name 结构可疑" ;;
        esac
    fi
}

_json_ok "status"     sh "$MOD/bin/status.sh"
_pv=$(sed -n 's/^version=//p' "$MOD/module.prop" 2>/dev/null | head -1)
_sv=$(sh "$MOD/bin/status.sh" 2>/dev/null | sed -n 's/.*"module":"\([^"]*\)".*/\1/p')
[ "$_pv" = "$_sv" ] && ok "status 版本号与 module.prop 一致（$_pv）" || bad "版本号不一致: prop=$_pv status=$_sv"
_json_ok "scanner"    sh "$MOD/engine/scanner.sh"
_json_ok "detector"   sh "$MOD/engine/detector.sh" json
_json_ok "adapter"    sh "$MOD/engine/adapter.sh" json
_json_ok "deps"       sh "$MOD/core/deps.sh" json
# classifier/planner/slots-detail 需要全量扫描，容器慢，只在 --full 时跑
if [ "$1" = "--full" ]; then
    _json_ok "classifier" sh "$MOD/engine/classifier.sh"
    _json_ok "planner"    sh "$MOD/engine/planner.sh"
    _json_ok "slots-detail" sh "$MOD/bin/omni.sh" slots-detail
fi

# ---------- 3. 缓存一致性 ----------
sect "扫描缓存"
rm -f "$MOD/config/scan-cache.json" "$MOD/config/scan-cache.key" 2>/dev/null
A=$(sh "$MOD/engine/scanner.sh" 2>/dev/null)
B=$(sh "$MOD/engine/scanner.sh" 2>/dev/null)
if [ "$A" = "$B" ] && [ -n "$A" ]; then ok "缓存前后输出一致"; else bad "缓存前后不一致"; fi
[ -f "$MOD/config/scan-cache.json" ] && ok "缓存文件已写入" || bad "缓存文件未生成"

# ---------- 4. 分类准确性 ----------
sect "分类准确性"
_t() {
    want="$1"; got="$2"; label="$3"
    [ "$want" = "$got" ] && ok "$label → $got" || bad "$label 期望 $want 实得 $got"
}

if [ "$HAVE_PY" = "1" ]; then
    CLASS_T=$(sh "$MOD/engine/classifier.sh" tsv 2>/dev/null)
    _role() { printf '%s\n' "$CLASS_T" | awk -F'\t' -v n="$1" '$1==n{print $4; exit}'; }

    _t "fallback"  "$(_role CarroisGothicSC-Regular.ttf)"  "CarroisGothicSC（含 SC 但不是中文）"
    _t "clock"     "$(_role AndroidClock.ttf)"             "AndroidClock"
    _t "core-main" "$(_role MiSansVF_Overlay.ttf)"         "MiSansVF_Overlay（系统主字体入口）"

    _fam() { printf '%s\n' "$CLASS_T" | awk -F'\t' -v n="$1" '$1==n{print $6; exit}'; }
    SANS_ROLE=$(printf '%s\n' "$CLASS_T" | awk -F'\t' '$6=="sans-serif"{print $4; exit}')
    [ "$SANS_ROLE" = "serif" ] && bad "sans-serif 被误判为 serif" || ok "sans-serif 未被误判为 serif"
else
    printf '  (无 python3，跳过分类细节)\n'
fi

# ---------- 5. 幂等性 ----------
sect "幂等性"
# 造一个临时字体配置，跑两次 mount-engine（写到模块内 system/fonts，不碰系统）
SRC=""
for c in /system/fonts/NotoSerif-Regular.ttf /system/fonts/AndroidClock.ttf /system/fonts/Roboto-Regular.ttf; do
    [ -f "$c" ] && { SRC="$c"; break; }
done

if [ -n "$SRC" ] && [ "$1" = "--full" ]; then
    cp -f "$SRC" "$MOD/fonts/_selftest.ttf" 2>/dev/null
    printf '%s' "_selftest.ttf" > "$MOD/config/current" 2>/dev/null

    R1=$(sh "$MOD/engine/mount-engine.sh" 2>/dev/null)
    N1=$(ls "$MOD/system/fonts" 2>/dev/null | grep -cE '\.(ttf|otf|ttc)$')
    R2=$(sh "$MOD/engine/mount-engine.sh" 2>/dev/null)
    N2=$(ls "$MOD/system/fonts" 2>/dev/null | grep -cE '\.(ttf|otf|ttc)$')

    [ "$N1" = "$N2" ] && [ "$N1" -gt 0 ] && ok "重复执行槽位数稳定（$N1）" || bad "重复执行槽位变化（$N1 → $N2）"

    # 清理
    rm -f "$MOD/fonts/_selftest.ttf" "$MOD/config/current" "$MOD/config/applied" "$MOD/config/font.md5" 2>/dev/null
    for f in "$MOD/system/fonts"/*.ttf "$MOD/system/fonts"/*.otf "$MOD/system/fonts"/*.ttc; do
        [ -L "$f" ] && rm -f "$f" 2>/dev/null
    done
    ok "测试数据已清理"
else
    printf '  (找不到可用测试字体，跳过)\n'
fi

# ---------- 6. 开机守卫 ----------
sect "开机守卫"
rm -f "$MOD/config/boot-state" "$MOD/config/current.disabled" "$MOD/config/late-failed" 2>/dev/null
sh "$MOD/engine/boot-guard.sh" late-check 2>/dev/null
[ ! -f "$MOD/config/current.disabled" ] && ok "无状态时 late-check 不动配置" || bad "无状态时误触发回滚"

printf 'phase=committed\nboot_id=t\n' > "$MOD/config/boot-state" 2>/dev/null
printf '_selftest.ttf' > "$MOD/config/current" 2>/dev/null
sh "$MOD/engine/boot-guard.sh" late-check 2>/dev/null
if [ -f "$MOD/config/current.disabled" ] && [ ! -f "$MOD/config/boot-state" ]; then
    ok "SystemUI 缺失时 late-check 正确回滚"
else
    bad "late-check 回滚未生效"
fi
# commit 门禁：booting 状态必须被拒绝
printf 'phase=booting\n' > "$MOD/config/boot-state" 2>/dev/null
OUT=$(OMNI_SKIP_WAIT=1 sh "$MOD/engine/boot-guard.sh" commit 2>/dev/null)
case "$OUT" in
    *'"ok":false'*) ok "commit 拒绝未 verify 的事务" ;;
    *) bad "commit 未拦截 booting: $OUT" ;;
esac
# mounted 状态应能提交（测试模式跳过等待）
printf 'phase=mounted\n' > "$MOD/config/boot-state" 2>/dev/null
OMNI_SKIP_WAIT=1 sh "$MOD/engine/boot-guard.sh" commit >/dev/null 2>&1
grep -q 'phase=committed' "$MOD/config/boot-state" 2>/dev/null \
    && ok "mounted 事务可提交" || bad "mounted 事务未提交"

rm -f "$MOD/config/current.disabled" "$MOD/config/late-failed" "$MOD/config/boot-state" "$MOD/config/dmesg-mark" 2>/dev/null
ok "守卫测试数据已清理"

# ---------- 7. Core Engine ----------
sect "Core Engine"
# 依赖检测
sh "$MOD/core/deps.sh" check >/dev/null 2>&1 && ok "deps.sh check" || bad "deps.sh check 失败"
sh "$MOD/core/deps.sh" json 2>/dev/null | grep -q '"ok"' && ok "deps.sh json" || bad "deps.sh json 非法"

# 错误码
[ "$(sh "$MOD/core/error.sh" 4002 2>/dev/null)" = "4002: 挂载失败" ] && ok "error.sh 错误码" || bad "error.sh 错误码"

# JSON 转义
J=$(sh "$MOD/core/jstr.sh" '中文"测试'$'\t''x' 2>/dev/null)
printf '%s' "$J" | grep -q '\\"' && ok "jstr.sh 转义引号" || bad "jstr.sh 转义失败"

# 配置原子读写
sh "$MOD/core/config.sh" set current "_selftest.ttf" >/dev/null 2>&1
[ "$(sh "$MOD/core/config.sh" get current 2>/dev/null)" = "_selftest.ttf" ] && ok "config.sh 读写" || bad "config.sh 读写失败"
sh "$MOD/core/config.sh" set "../../etc/passwd" x >/dev/null 2>&1
[ "$(sh "$MOD/core/config.sh" get "../../etc/passwd" 2>/dev/null)" = "" ] && ok "config.sh 拒绝路径穿越" || bad "config.sh 路径穿越未拦"
sh "$MOD/core/config.sh" del current >/dev/null 2>&1
ok "core 测试数据已清理"

# ---------- 8. Mount Backend ----------
sect "Mount Backend"
sh "$MOD/mount/backend/unsupported.sh" apply 2>/dev/null | grep -q '"mode":"safe"'     && ok "unsupported 返回安全模式" || bad "unsupported 异常"
sh "$MOD/mount/backend/standalone_bind.sh" detect 2>/dev/null | grep -q '"backend"'     && ok "standalone_bind detect" || bad "standalone_bind detect 异常"
sh "$MOD/mount/backend/theme_copy.sh" verify 2>/dev/null | grep -q '"ok"'     && ok "theme_copy verify 可用" || bad "theme_copy verify 异常"
sh "$MOD/engine/mount-engine.sh" 2>/dev/null | grep -q '"ok"'     && ok "mount-engine 转发正常" || bad "mount-engine 转发异常"

# 字体引擎
sect "Font Engine"
FT=""
for c in /system/fonts/NotoSerif-Regular.ttf /system/fonts/AndroidClock.ttf; do
    [ -f "$c" ] && { FT="$c"; break; }
done
if [ -n "$FT" ]; then
    sh "$MOD/font/engine.sh" info "$FT" 2>/dev/null | grep -q '"ok":true'         && ok "font/engine info" || bad "font/engine info 失败"
    sh "$MOD/font/engine.sh" validate "$FT" 2>/dev/null | grep -q '"ok":true'         && ok "font/engine validate" || bad "font/engine validate 失败"
    V=$(sh "$MOD/font/engine.sh" coverage "$FT" 2>/dev/null)
    case "$V" in latin|cjk|unknown) ok "font/engine coverage = $V" ;; *) bad "coverage 异常: $V" ;; esac

    # 语言判定（槽位匹配依赖它）
    LT=$(MODDIR="$MOD" sh "$MOD/engine/lang.sh" /system/fonts/NotoSerif-Regular.ttf 2>/dev/null)
    case "$LT" in latin|both) ok "lang 判定拉丁字体 = $LT" ;; *) bad "lang 拉丁 = ${LT:-空}" ;; esac
    if [ -f /system/fonts/NotoSansCJK-Regular.ttc ]; then
        CT=$(MODDIR="$MOD" sh "$MOD/engine/lang.sh" /system/fonts/NotoSansCJK-Regular.ttc 2>/dev/null)
        case "$CT" in cjk|both) ok "lang 判定 CJK 字体 = $CT" ;; *) bad "lang CJK = ${CT:-空}" ;; esac
        T0=$(date +%s)
        MODDIR="$MOD" sh "$MOD/font/engine.sh" unicode /system/fonts/NotoSansCJK-Regular.ttc >/dev/null 2>&1
        T1=$(date +%s); DT=$((T1-T0))
        [ "$DT" -le 10 ] && ok "unicode 扫 CJK TTC ${DT}s" || bad "unicode 扫 CJK TTC ${DT}s 超 10s"
    fi
else
    printf '  (无测试字体，跳过)
'
fi

# ---------- 9. Adapter ----------
sect "Adapter"
MGR=$(sh "$MOD/engine/adapter.sh" manager 2>/dev/null)
ROM=$(sh "$MOD/engine/adapter.sh" rom 2>/dev/null)
STR=$(sh "$MOD/engine/adapter.sh" strategy 2>/dev/null)
case "$MGR" in
    Magisk|KernelSU|KernelSU-Next|SukiSU|APatch) ok "manager = $MGR（已识别）" ;;
    Generic) ok "manager = Generic（容器无管理器，兜底正确）" ;;
    *) bad "manager 异常: $MGR" ;;
esac
# 关键：如果存在具体管理器目录却返回 Generic，说明被兜底截走
if [ "$MGR" = "Generic" ]; then
    for d in /data/adb/magisk /data/adb/ksu /data/adb/ap; do
        [ -d "$d" ] && bad "存在 $d 但返回 Generic（兜底抢占）"
    done
fi
[ -n "$ROM" ] && ok "rom = $ROM" || bad "rom 为空"
case "$STR" in theme-copy|module-mount|none) ok "strategy = $STR" ;; *) bad "strategy 非法: $STR" ;; esac

# ---------- 汇总 ----------
sect "结果"
printf '  通过 %d，失败 %d\n' "$PASS" "$FAIL"
[ "$FAIL" = "0" ] && { printf '\n\033[32m全部通过\033[0m\n'; exit 0; }
printf '\n\033[31m有失败项\033[0m\n'
exit 1
