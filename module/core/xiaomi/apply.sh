#!/system/bin/sh
# Xiaomi runtime overlay guard for the observed Redmi K100PM profile.
# Writes remain disabled until the complete FontManager map is implemented and device-validated.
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
  [ -f "$STATE" ] || { ofx_apply_error "NO_XIAOMI_OVERLAY" "没有由 Xiaomi Runtime Overlay 创建的覆盖记录。"; return 1; }
  if [ ! -s "$MODDIR/config/mount-txn" ]; then
    for _slot in Roboto-Regular.ttf MiSansL3.otf NotoSansCJK-Regular.ttc; do
      [ ! -e "$MODDIR/system/fonts/$_slot" ] && [ ! -L "$MODDIR/system/fonts/$_slot" ] || {
        ofx_apply_error "MISSING_TRANSACTION_WITH_PAYLOAD" "事务记录缺失但模块覆盖文件仍存在；请先禁用模块并导出诊断。"
        return 1
      }
    done
    rm -f "$STATE"
    printf '{"ok":true,"restored":true,"already_absent":true,"requires_reboot":true,"message":"覆盖事务已不存在，未发现残留目标文件。重启后确认原字体。"}\n'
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
