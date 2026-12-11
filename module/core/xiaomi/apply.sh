#!/system/bin/sh
# Experimental Xiaomi runtime overlay for the validated Redmi K100PM profile.
# This is deliberately opt-in and fails closed on any unrecognized mapping.
MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/../.." 2>/dev/null && pwd)}
export MODDIR
OFX_TEST_SOURCE_ONLY=1 . "$MODDIR/core/xiaomi/profile.sh"
STATE="$MODDIR/config/xiaomi-runtime-overlay.state"
MOUNT_BACKEND="$MODDIR/mount/backend/magic_mount.sh"
TAB=$(printf '\t')

ofx_apply_error() {
  _code="$1"; _message="$2"
  printf '{"ok":false,"code":'; ofx_q "$_code"
  printf ',"message":'; ofx_q "$_message"
  printf ',"writable":false}\n'
  return 1
}
ofx_valid_leaf() {
  case "$1" in ''|.|..|.*|*/*) return 1 ;; esac
  printf '%s' "$1" | LC_ALL=C grep '[[:cntrl:]]' >/dev/null 2>&1 && return 1
  return 0
}
ofx_percent() {
  printf '%s' "$1" | sed -n "s/.*\"$2\":\\([0-9][0-9]*\\).*/\\1/p" | head -1
}
ofx_validate_source() {
  _name="$1"; _required="$2"; _file="$MODDIR/fonts/$_name"
  ofx_valid_leaf "$_name" || { echo "invalid-name"; return 1; }
  [ -s "$_file" ] || { echo "missing-file"; return 1; }
  _fmt=$(sh "$MODDIR/font/engine.sh" format "$_file" 2>/dev/null)
  case "$_fmt" in TTF|OTF) ;; *) echo "unsupported-format"; return 1 ;; esac
  _valid=$(sh "$MODDIR/font/engine.sh" validate "$_file" 2>/dev/null)
  case "$_valid" in *'"ok":true'*) ;; *) echo "font-validation-failed"; return 1 ;; esac
  # Keep apply-time checks bounded. The current engine returns a glyph-count class.
  _coverage=$(sh "$MODDIR/font/engine.sh" coverage "$_file" 2>/dev/null) || { echo "cmap-unavailable"; return 1; }
  case "$_required:$_coverage" in
    cjk:cjk|latin:latin|latin:cjk) ;;
    cjk:*) echo "cjk-coverage-insufficient"; return 1 ;;
    latin:*) echo "latin-coverage-insufficient"; return 1 ;;
    *) echo "invalid-coverage-class"; return 1 ;;
  esac
  echo "ok"
}
ofx_runtime_map_ok() {
  printf '%s\n' "$OFX_RUNTIME_DUMP" | awk '
    /^  Named Family \(sans-serif\)/ { family="latin"; next }
    /^  Fallback Family .*lang="zh"/ && $0 !~ /zh-Hans|zh-Hant/ { family="zh"; next }
    /^  Fallback Family .*lang="zh-Hans"/ { family="zhHans"; next }
    /^  Fallback Family .*lang="zh-Hant/ { family="zhHant"; next }
    /^  Fallback Family .*lang="ja"/ { family="ja"; next }
    /^  Fallback Family .*lang="ko"/ { family="ko"; next }
    /style = FontStyle/ {
      if (family=="latin" && /path = \/system\/fonts\/Roboto-Regular[.]ttf/) latin=1
      if (family=="zh" && /path = \/system\/fonts\/MiSansL3[.]otf/) zh=1
      if (family=="zhHans" && /path = \/system\/fonts\/NotoSansCJK-Regular[.]ttc, index = 2/) zhHans=1
      if (family=="zhHant" && /path = \/system\/fonts\/NotoSansCJK-Regular[.]ttc, index = 3/) zhHant=1
      if (family=="ja" && /path = \/system\/fonts\/NotoSansCJK-Regular[.]ttc/) ja=1
      if (family=="ko" && /path = \/system\/fonts\/NotoSansCJK-Regular[.]ttc, index = 1/) ko=1
    }
    END { if (latin && zh && zhHans && zhHant && ja && ko) print "ok"; else print "mismatch" }
  '
}
ofx_manager_gate() {
  . "$MODDIR/core/v4/manager-detect.sh" 2>/dev/null
  . "$MODDIR/core/v4/manager-capabilities.sh" 2>/dev/null
  ofv4_detect_manager
  ofv4_detect_manager_capabilities
  case "$OFV4_MANAGER" in
    kernelsu|kernelsu_next|sukisu|apatch)
      [ "$OFV4_PROVIDER_VALIDATION" = metadata-confirmed ] || return 1
      [ "$OFV4_PROVIDER_DISABLED" = false ] || return 1
      [ "$OFV4_PROVIDER_SKIP_MOUNT" = false ] || return 1
      [ "$OFV4_PROVIDER_REMOVE_PENDING" = false ] || return 1
      # KSU-family runtime overlay is enabled only when the target mountpoint
      # is visible in this process namespace; metadata alone is insufficient.
      awk '$5=="/system/fonts" {found=1} END{exit !found}' /proc/self/mountinfo 2>/dev/null || return 1
      ;;
    magisk)
      [ "$(sh "$MODDIR/engine/adapter.sh" magic 2>/dev/null)" = 1 ] || return 1
      ;;
    *) return 1 ;;
  esac
}
ofx_txn_is_ours() {
  [ -f "$MODDIR/config/mount-txn" ] || return 1
  awk -F '\t' '
    NF>=4 {
      n++
      if (!(($1=="system") && ($2=="Roboto-Regular.ttf" || $2=="MiSansL3.otf" || $2=="NotoSansCJK-Regular.ttc"))) bad=1
    }
    END { exit !(n==3 && !bad) }
  ' "$MODDIR/config/mount-txn" 2>/dev/null
}
ofx_apply() {
  ofx_detect
  [ "$OFX_ROM" = hyperos ] || { ofx_apply_error "ROM_NOT_VALIDATED" "当前实验后端仅验证了 HyperOS；MIUI 或未知系统暂不开放写入。"; return 1; }
  [ "$OFX_DEVICE" = songyuan ] && [ "$OFX_SDK" = 37 ] || {
    ofx_apply_error "DEVICE_PROFILE_NOT_VALIDATED" "当前可写实验 Profile 仅对应 Redmi K100PM / songyuan / Android 17；其他设备只允许诊断。"
    return 1
  }
  ofx_manager_gate || { ofx_apply_error "ROOT_PROVIDER_NOT_VALIDATED" "当前 Root 管理器或挂载提供者能力未通过安全门禁。"; return 1; }
  command -v cksum >/dev/null 2>&1 || { ofx_apply_error "CHECKSUM_TOOL_MISSING" "系统缺少 cksum，无法建立重启后的覆盖指纹验证。"; return 1; }
  ofx_runtime_dump
  [ "$OFX_RUNTIME_STATUS" = observed ] || { ofx_apply_error "RUNTIME_CONFIG_UNAVAILABLE" "无法读取完整 FontManagerService 配置。"; return 1; }
  [ "$(ofx_runtime_map_ok)" = ok ] || { ofx_apply_error "RUNTIME_MAP_MISMATCH" "运行时字体路径或 TTC face index 与已验证的 songyuan Profile 不一致，拒绝写入。"; return 1; }
  # The captured ROM XML contains an additional primary zh-Hans variable family
  # (MiSansVF.ttf) as well as the MiSansL3 generic fallback and TTC face 2.
  # This backend currently replaces only MiSansL3 and leaves the actual primary
  # Simplified-Chinese family untouched. Never report that partial overlay as
  # a successful global font application.
  ofx_apply_error "TARGET_MAP_INCOMPLETE" "当前 HyperOS 字体映射包含 MiSansVF 主字体族、MiSansL3 通用回退和 NotoSansCJK TTC 第 2 面；本版本尚未完整替换并验证这些入口，已安全拒绝写入。"
  return 1
}
ofx_restore() {
  [ -f "$STATE" ] || { ofx_apply_error "NO_XIAOMI_OVERLAY" "没有由 Xiaomi Runtime Overlay 创建的覆盖记录。"; return 1; }
  if [ ! -s "$MODDIR/config/mount-txn" ]; then
    for _slot in Roboto-Regular.ttf MiSansL3.otf NotoSansCJK-Regular.ttc; do
      [ ! -e "$MODDIR/system/fonts/$_slot" ] && [ ! -L "$MODDIR/system/fonts/$_slot" ] || {
        ofx_apply_error "MISSING_TRANSACTION_WITH_PAYLOAD" "事务记录缺失但模块覆盖文件仍存在；请先禁用模块并导出诊断。"
        return 1
      }
    done
    rm -f "$STATE"
    printf '{"ok":true,"restored":true,"already_absent":true,"requires_reboot":true,"message":"覆盖事务已不存在，未发现残留目标文件。重启后确认原字体。"}\\n'
    return 0
  fi
  ofx_txn_is_ours || { ofx_apply_error "FOREIGN_MOUNT_TRANSACTION" "当前挂载事务与小米实验覆盖记录不一致，拒绝自动恢复。"; return 1; }
  _out=$(sh "$MOUNT_BACKEND" rollback 2>/dev/null)
  case "$_out" in *'"ok":true'*) rm -f "$STATE"; printf '{"ok":true,"restored":true,"requires_reboot":true,"message":"小米实验性系统字体覆盖已恢复，请重启验证原字体。"}\n' ;; *)
    ofx_apply_error "RESTORE_FAILED" "覆盖恢复失败：$_out"; return 1 ;;
  esac
}
if [ "${OFX_TEST_SOURCE_ONLY:-0}" != 1 ]; then
  case "${1:-apply}" in
    apply) ofx_apply ;;
    restore) ofx_restore ;;
    *) echo '{"ok":false,"error":"usage: xiaomi/apply.sh apply|restore"}'; exit 2 ;;
  esac
fi
