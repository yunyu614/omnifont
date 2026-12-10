#!/system/bin/sh
# OmniFont - 安装包结构校验
#
# 用法：sh test/verify-zip.sh [zip路径]
#
# 检查项都来自真实踩过的坑：
#   - system/fonts 缺失 → magic mount 静默失效（AOSP 全挂）
#   - module.prop 权限 600 → 部分管理器拒绝安装
#   - 脚本没有执行位 → 管理器无法调用

ROOT=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
ZIP="$1"
if [ -z "$ZIP" ]; then
    # 默认取 dist/ 里最新的 zip，不再写死旧版本
    ZIP=$(ls -t "$ROOT"/dist/*.zip 2>/dev/null | head -1)
fi
[ -n "$ZIP" ] || { echo "dist/ 下没有 zip，先执行 pack.sh"; exit 1; }

[ -f "$ZIP" ] || { echo "找不到 $ZIP"; exit 1; }
unzip -tq "$ZIP" >/dev/null 2>&1 || { echo "ZIP CRC/目录校验失败"; exit 1; }

printf '被测包: %s\n' "$ZIP"
printf '大小  : %s 字节\n' "$(stat -c %s "$ZIP" 2>/dev/null || echo '?')"
printf 'MD5   : %s\n' "$(md5sum "$ZIP" 2>/dev/null | cut -d' ' -f1)"
if command -v sha256sum >/dev/null 2>&1; then
    printf 'SHA256: %s\n' "$(sha256sum "$ZIP" 2>/dev/null | cut -d' ' -f1)"
fi
PV=$(unzip -p "$ZIP" module.prop 2>/dev/null | sed -n 's/^version=//p' | head -1)
printf '包内版本: %s\n\n' "${PV:-未知}"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  \033[32m✓\033[0m %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  \033[31m✗\033[0m %s\n' "$1"; }
sect(){ printf '\n\033[1m%s\033[0m\n' "$1"; }

LIST=$(unzip -l "$ZIP" 2>/dev/null)
[ -n "$LIST" ] || { echo "无法读取 ZIP（需要 unzip）"; exit 1; }

_has() { printf '%s' "$LIST" | grep -qE "(^|/)$1\$|[[:space:]]$1$"; }

sect "根目录必需文件"
for f in module.prop customize.sh post-fs-data.sh post-mount.sh service.sh uninstall.sh; do
    _has "$f" && ok "$f" || bad "缺 $f"
done

sect "ZIP 根目录与重复项"
printf '%s' "$LIST" | grep -qE '[[:space:]]module/module\.prop
for d in bin engine adapters/managers adapters/roms webroot fonts config backup system/fonts; do
    printf '%s' "$LIST" | grep -q " $d/\$" && ok "$d/" || bad "缺目录 $d/"
done

sect "引擎与适配器"
for f in engine/detector.sh engine/scanner.sh engine/classifier.sh engine/planner.sh \
         engine/mount-engine.sh engine/boot-guard.sh engine/adapter.sh engine/xml-parser.sh \
         core/preflight.sh core/v4/manager-detect.sh core/v4/manager-capabilities.sh \
         mount/core/apply.sh mount/backend/theme_copy.sh mount/backend/magic_mount.sh \
         mount/backend/standalone_bind.sh font/rename.sh font/engine.sh; do
    _has "$f" && ok "$f" || bad "缺 $f"
done
MGR=$(printf '%s' "$LIST" | grep -c "adapters/managers/.*\.sh$")
ROM=$(printf '%s' "$LIST" | grep -c "adapters/roms/.*\.sh$")
[ "$MGR" -ge 5 ] && ok "管理器适配器 $MGR 个" || bad "管理器适配器只有 $MGR 个"
[ "$ROM" -ge 8 ] && ok "ROM 适配器 $ROM 个" || bad "ROM 适配器只有 $ROM 个"

sect "权限位"
PERM=$(unzip -Z "$ZIP" 2>/dev/null)
printf '%s' "$PERM" | grep -qE "^-rwxr-xr-x.* customize\.sh$" && ok "customize.sh 可执行" || bad "customize.sh 缺执行位"
printf '%s' "$PERM" | grep -qE "^-rw-r--r--.* module\.prop$" && ok "module.prop 644" || bad "module.prop 权限不对"

sect "WebUI 声明"
printf '%s' "$LIST" | grep -q " webroot/index.html$" && ok "webroot/index.html" || bad "缺 webroot/index.html"
printf '%s' "$LIST" | grep -q " webroot/font-specimen.html$" && ok "webroot/font-specimen.html" || bad "缺字体样本测试页"
printf '%s' "$LIST" | grep -q " webroot/v4/font-specimen-evidence.js$" && ok "font-specimen-evidence.js" || bad "缺字体样本证据解析器"
printf '%s' "$LIST" | grep -q " webroot/v4/font-specimen-compare.js$" && ok "font-specimen-compare.js" || bad "缺字体样本对照解析器"
_mp=$(mktemp 2>/dev/null || echo /tmp/.on_mp.$$)
unzip -p "$ZIP" module.prop 2>/dev/null > "$_mp"
if grep -q '^webui=' "$_mp" 2>/dev/null; then ok "module.prop 声明 webui=1"; else bad "module.prop 缺 webui 声明"; fi
rm -f "$_mp" 2>/dev/null

sect "垃圾文件"
JUNK=$(printf '%s' "$LIST" | grep -E "\.(log|log\.old|tmp|swp|DS_Store)$|__MACOSX|\.git/" | head -5)
[ -z "$JUNK" ] && ok "无临时/日志/垃圾文件" || { bad "包含垃圾文件:"; printf '%s\n' "$JUNK" | sed 's/^/      /'; }

sect "大小"
SZ=$(stat -c %s "$ZIP" 2>/dev/null || echo 0)
if [ "$SZ" -gt 20000 ] && [ "$SZ" -lt 3000000 ]; then ok "包大小 $((SZ/1024)) KB"; else bad "包大小异常: $SZ 字节"; fi

sect "结果"
printf '  通过 %d，失败 %d\n' "$PASS" "$FAIL"
[ "$FAIL" = "0" ] && { printf '\n\033[32m结构完整\033[0m\n'; exit 0; }
printf '\n\033[31m结构有问题\033[0m\n'
exit 1
 && bad "错误地多包了一层 module/ 目录" || ok "module.prop 位于 ZIP 根目录"
DUP=$(unzip -Z1 "$ZIP" 2>/dev/null | sort | uniq -d | head -5)
[ -z "$DUP" ] && ok "无重复 ZIP 条目" || { bad "存在重复 ZIP 条目"; printf '%s\n' "$DUP" | sed 's/^/      /'; }

sect "必需目录"
for d in bin engine adapters/managers adapters/roms webroot fonts config backup system/fonts; do
    printf '%s' "$LIST" | grep -q " $d/\$" && ok "$d/" || bad "缺目录 $d/"
done

sect "引擎与适配器"
for f in engine/detector.sh engine/scanner.sh engine/classifier.sh engine/planner.sh \
         engine/mount-engine.sh engine/boot-guard.sh engine/adapter.sh engine/xml-parser.sh \
         core/preflight.sh core/v4/manager-detect.sh core/v4/manager-capabilities.sh \
         mount/core/apply.sh mount/backend/theme_copy.sh mount/backend/magic_mount.sh \
         mount/backend/standalone_bind.sh font/rename.sh font/engine.sh; do
    _has "$f" && ok "$f" || bad "缺 $f"
done
MGR=$(printf '%s' "$LIST" | grep -c "adapters/managers/.*\.sh$")
ROM=$(printf '%s' "$LIST" | grep -c "adapters/roms/.*\.sh$")
[ "$MGR" -ge 5 ] && ok "管理器适配器 $MGR 个" || bad "管理器适配器只有 $MGR 个"
[ "$ROM" -ge 8 ] && ok "ROM 适配器 $ROM 个" || bad "ROM 适配器只有 $ROM 个"

sect "权限位"
PERM=$(unzip -Z "$ZIP" 2>/dev/null)
printf '%s' "$PERM" | grep -qE "^-rwxr-xr-x.* customize\.sh$" && ok "customize.sh 可执行" || bad "customize.sh 缺执行位"
printf '%s' "$PERM" | grep -qE "^-rw-r--r--.* module\.prop$" && ok "module.prop 644" || bad "module.prop 权限不对"

sect "WebUI 声明"
printf '%s' "$LIST" | grep -q " webroot/index.html$" && ok "webroot/index.html" || bad "缺 webroot/index.html"
printf '%s' "$LIST" | grep -q " webroot/font-specimen.html$" && ok "webroot/font-specimen.html" || bad "缺字体样本测试页"
printf '%s' "$LIST" | grep -q " webroot/v4/font-specimen-evidence.js$" && ok "font-specimen-evidence.js" || bad "缺字体样本证据解析器"
printf '%s' "$LIST" | grep -q " webroot/v4/font-specimen-compare.js$" && ok "font-specimen-compare.js" || bad "缺字体样本对照解析器"
_mp=$(mktemp 2>/dev/null || echo /tmp/.on_mp.$$)
unzip -p "$ZIP" module.prop 2>/dev/null > "$_mp"
if grep -q '^webui=' "$_mp" 2>/dev/null; then ok "module.prop 声明 webui=1"; else bad "module.prop 缺 webui 声明"; fi
rm -f "$_mp" 2>/dev/null

sect "垃圾文件"
JUNK=$(printf '%s' "$LIST" | grep -E "\.(log|log\.old|tmp|swp|DS_Store)$|__MACOSX|\.git/" | head -5)
[ -z "$JUNK" ] && ok "无临时/日志/垃圾文件" || { bad "包含垃圾文件:"; printf '%s\n' "$JUNK" | sed 's/^/      /'; }

sect "大小"
SZ=$(stat -c %s "$ZIP" 2>/dev/null || echo 0)
if [ "$SZ" -gt 20000 ] && [ "$SZ" -lt 3000000 ]; then ok "包大小 $((SZ/1024)) KB"; else bad "包大小异常: $SZ 字节"; fi

sect "结果"
printf '  通过 %d，失败 %d\n' "$PASS" "$FAIL"
[ "$FAIL" = "0" ] && { printf '\n\033[32m结构完整\033[0m\n'; exit 0; }
printf '\n\033[31m结构有问题\033[0m\n'
exit 1
