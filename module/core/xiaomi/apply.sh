#!/system/bin/sh
# Xiaomi runtime overlay guard for the observed Redmi K100PM profile.
# Writes remain disabled until the complete FontManager map is implemented and device-validated.
MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/../.." 2>/dev/null && pwd)}
export MODDIR
OFX_TEST_SOURCE_ONLY=1 . "$MODDIR/core/xiaomi/profile.sh"
STATE="$MODDIR/config/xiaomi-runtime-overlay.state"

ofx_apply_error() {
  _code="$1"; _message="$2"
  printf '{"ok":false,"code":'; ofx_q "$_code"
  printf ',"message":'; ofx_q "$_message"
  printf ',"writable":false}\n'
  return 1
}
ofx_txn_is_ours() {
  _txn="$MODDIR/config/mount-txn"
  [ -f "$_txn" ] && [ ! -L "$_txn" ] && [ ! -L "$MODDIR/config" ] || return 1
  [ ! -L "$MODDIR/system" ] && [ ! -L "$MODDIR/system/fonts" ] || return 1
  _rows=$(LC_ALL=C awk -F '\t' '
    /^---$/ { if (body++) bad=1; next }
    !body { if ($0 !~ /^(txn|parts|count|time)=/) bad=1; next }
    {
      if (NF!=4 || $1!="system" || seen[$2]++ ||
          ($2!="Roboto-Regular.ttf" && $2!="MiSansL3.otf" && $2!="NotoSansCJK-Regular.ttc") ||
          $3=="" || $3 ~ /[\/[:cntrl:]]/ || $3=="." || $3==".." ||
          length($4)!=64 || $4 ~ /[^0-9a-f]/) bad=1
      print $2 " " $4
      n++
    }
    END { exit !(body==1 && n==3 && !bad) }
  ' "$_txn") || return 1
  while IFS=' ' read -r _slot _hash; do
    _file="$MODDIR/system/fonts/$_slot"
    [ -f "$_file" ] && [ ! -L "$_file" ] && [ "$(ofx_sha "$_file")" = "$_hash" ] || return 1
  done <<EOF
$_rows
EOF
}
ofx_apply() {
  ofx_detect
  [ "$OFX_ROM" = hyperos ] && [ "$OFX_DEVICE" = songyuan ] && [ "$OFX_SDK" = 37 ] || {
    ofx_apply_error "DEVICE_PROFILE_NOT_VALIDATED" "当前只识别 Redmi K100PM / songyuan / HyperOS / Android 17；其他设备只允许只读诊断。"
    return 1
  }
  # Current device evidence includes Xiaomi mi_fonts_customization.xml:
  # new-locale-family / prepend / zh-Hans / MiSansVF. Base font XML also
  # declares MiSansVF and a later Noto TTC face-2 family. The runtime dump,
  # merged customization provenance, actual Typeface selection, binary face
  # compatibility and shared TTC consumers are not yet fully reconciled.
  # Keep the write path fail-closed; never infer active precedence from a
  # single XML file or from locale labels alone.
  ofx_apply_error "TARGET_MAP_INCOMPLETE" "已观察到小米 mi_fonts_customization.xml 将 MiSansVF 以 new-locale-family/prepend 加入 zh-Hans；基础 XML 另有 MiSansVF 与 NotoSansCJK TTC face 2。当前尚未证明 OEM 配置合并后的运行时优先级、实际 Typeface 选择、全部字体 face/axis 兼容性及 TTC 共享引用关系，继续拒绝写入。"
  return 1
}
ofx_restore() {
  { [ -f "$STATE" ] && [ ! -L "$STATE" ] && [ ! -L "$MODDIR/config" ]; } || { ofx_apply_error "NO_XIAOMI_OVERLAY" "没有由 Xiaomi Runtime Overlay 创建的覆盖记录。"; return 1; }
  _pending="$MODDIR/config/xiaomi-legacy-rollback-pending.tsv"
  if [ -e "$_pending" ] || [ -L "$_pending" ]; then
    ofx_apply_error "ROLLBACK_VERIFICATION_REQUIRED" "此前已撤下模块覆盖；重启并核对原字体后才可确认恢复。"; return 1
  fi
  if [ ! -s "$MODDIR/config/mount-txn" ]; then
    for _slot in Roboto-Regular.ttf MiSansL3.otf NotoSansCJK-Regular.ttc; do
      [ ! -e "$MODDIR/system/fonts/$_slot" ] && [ ! -L "$MODDIR/system/fonts/$_slot" ] || {
        ofx_apply_error "MISSING_TRANSACTION_WITH_PAYLOAD" "事务记录缺失但模块覆盖文件仍存在；请先禁用模块并导出诊断。"
        return 1
      }
    done
    rm -f "$STATE" || { ofx_apply_error "RESTORE_FAILED" "无法清理失效的旧标记。"; return 1; }
    printf '{"ok":true,"restored":false,"already_absent":true,"requires_reboot":true,"message":"覆盖事务已不存在，未发现残留目标文件。重启后确认原字体。"}\n'
    return 0
  fi
  ofx_txn_is_ours || { ofx_apply_error "FOREIGN_MOUNT_TRANSACTION" "当前挂载事务与小米实验覆盖记录不一致，拒绝自动恢复。"; return 1; }
  # Do not call generic rollback here: it can restore unrelated staging
  # backups and remove other managed directories. Verify the whole journal
  # before touching any owned file; keep it on errors for manual recovery.
  for _slot in Roboto-Regular.ttf MiSansL3.otf NotoSansCJK-Regular.ttc; do
    _file="$MODDIR/system/fonts/$_slot"
    _expected=$(awk -F '\t' -v slot="$_slot" '$1=="system" && $2==slot {print $4}' "$MODDIR/config/mount-txn")
    if ! { [ -f "$_file" ] && [ ! -L "$_file" ] && [ -n "$_expected" ] &&
      [ "$(ofx_sha "$_file")" = "$_expected" ] && rm -f "$_file" && [ ! -e "$_file" ] && [ ! -L "$_file" ]; }; then
      ofx_apply_error "RESTORE_FAILED" "无法安全移除覆盖文件 $_slot；已保留事务记录。"; return 1
    fi
  done
  mv "$MODDIR/config/mount-txn" "$_pending" || {
    ofx_apply_error "RESTORE_FAILED" "覆盖文件已撤下，但无法保留待重启检查的记录。"; return 1
  }
  printf '%s\n' '{"ok":true,"restored":false,"state":"rollback-pending","requires_reboot":true,"message":"已撤下模块覆盖文件；重启并核对系统字体后才能确认恢复。"}'
}
if [ "${OFX_TEST_SOURCE_ONLY:-0}" != 1 ]; then
  case "${1:-apply}" in
    apply) ofx_apply ;;
    restore) ofx_restore ;;
    *) echo '{"ok":false,"error":"usage: xiaomi/apply.sh apply|restore"}'; exit 2 ;;
  esac
fi
