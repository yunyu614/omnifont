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
  for _target in /system/fonts/Roboto-Regular.ttf /system/fonts/MiSansL3.otf /system/fonts/NotoSansCJK-Regular.ttc; do
    [ -s "$_target" ] || { ofx_apply_error "SYSTEM_TARGET_MISSING" "系统目标字体文件缺失：$_target"; return 1; }
  done
  _faces=$(sh "$MODDIR/font/engine.sh" ttc-faces /system/fonts/NotoSansCJK-Regular.ttc 2>/dev/null)
  [ "$_faces" = 4 ] || { ofx_apply_error "TTC_LAYOUT_UNSUPPORTED" "系统 NotoSansCJK-Regular.ttc 面数不是 4，不能保证 face index。"; return 1; }

  _current=$(cat "$MODDIR/config/current" 2>/dev/null | tr -d '\r\n')
  [ -n "$_current" ] || { ofx_apply_error "NO_ACTIVE_FONT" "请先在字体库选择一个字体。"; return 1; }
  _latin=$(cat "$MODDIR/config/latin" 2>/dev/null | tr -d '\r\n')
  _cjk=$(cat "$MODDIR/config/cjk" 2>/dev/null | tr -d '\r\n')
  # Never silently promote the selected CJK/current font into Roboto.
  # If no Latin font is explicitly selected, keep the ROM original.
  [ -n "$_cjk" ] || _cjk="$_current"
  if [ -n "$_latin" ]; then
    _latin_ok=$(ofx_validate_source "$_latin" latin) || { ofx_apply_error "LATIN_FONT_UNSUITABLE" "Latin 字体校验失败：$_latin（$_latin_ok）。"; return 1; }
  else
    _latin="__OMNIFONT_KEEP_SYSTEM_LATIN__"
  fi
  _cjk_ok=$(ofx_validate_source "$_cjk" cjk) || { ofx_apply_error "CJK_FONT_UNSUITABLE" "中文字体校验失败：$_cjk（$_cjk_ok）。"; return 1; }

  # Preserve the OEM TTC byte-for-byte. Do not rebuild a font collection at runtime.
  # The selected CJK font is applied to MiSansL3 zh fallback; OEM TTC remains intact.
  WORK="$MODDIR/tmp/xiaomi-runtime-$$"
  mkdir -p "$WORK" || { ofx_apply_error "WORKDIR_FAILED" "无法创建字体暂存目录。"; return 1; }
  chmod 0700 "$WORK" 2>/dev/null
  trap 'rm -rf "$WORK" 2>/dev/null' EXIT HUP INT TERM
  cp -p /system/fonts/NotoSansCJK-Regular.ttc "$WORK/original.ttc" 2>/dev/null || {
    ofx_apply_error "TTC_COPY_FAILED" "无法暂存系统原始 CJK TTC。"; return 1
  }
  cp -p "$WORK/original.ttc" "$WORK/OmniFont-Xiaomi-CJK.ttc" 2>/dev/null || {
    ofx_apply_error "TTC_STAGE_FAILED" "无法保留系统原始 CJK TTC。"; return 1
  }
  cmp -s /system/fonts/NotoSansCJK-Regular.ttc "$WORK/OmniFont-Xiaomi-CJK.ttc" 2>/dev/null || {
    ofx_apply_error "TTC_BYTE_MISMATCH" "系统 CJK TTC 暂存后字节不一致。"; return 1
  }
  if [ "$_latin" = "__OMNIFONT_KEEP_SYSTEM_LATIN__" ]; then
    cp -p /system/fonts/Roboto-Regular.ttf "$WORK/latin-source.ttf" 2>/dev/null || { ofx_apply_error "LATIN_COPY_FAILED" "无法保留系统原始 Latin 字体。"; return 1; }
  else
    cp -p "$MODDIR/fonts/$_latin" "$WORK/latin-source.ttf" 2>/dev/null || { ofx_apply_error "LATIN_COPY_FAILED" "无法暂存 Latin 字体。"; return 1; }
  fi
  cp -p "$MODDIR/fonts/$_cjk" "$WORK/cjk-source.ttf" 2>/dev/null || { ofx_apply_error "CJK_COPY_FAILED" "无法暂存中文字体。"; return 1; }
  cmp -s "$MODDIR/fonts/$_cjk" "$WORK/cjk-source.ttf" 2>/dev/null || {
    ofx_apply_error "CJK_BYTE_MISMATCH" "中文字体暂存后字节不一致。"; return 1
  }
  _latin_fmt=$(sh "$MODDIR/font/engine.sh" format "$WORK/latin-source.ttf" 2>/dev/null)
  case "$_latin_fmt" in TTF|OTF) ;; *) ofx_apply_error "LATIN_STAGING_INVALID" "Latin 字体暂存文件格式异常。"; return 1 ;; esac
  _cjk_fmt=$(sh "$MODDIR/font/engine.sh" format "$WORK/cjk-source.ttf" 2>/dev/null)
  case "$_cjk_fmt" in TTF|OTF) ;; *) ofx_apply_error "CJK_STAGING_INVALID" "中文字体暂存文件格式异常。"; return 1 ;; esac
  _faces_check=$(sh "$MODDIR/font/engine.sh" ttc-faces "$WORK/OmniFont-Xiaomi-CJK.ttc" 2>/dev/null)
  [ "$_faces_check" = 4 ] || { ofx_apply_error "TTC_LAYOUT_UNSUPPORTED" "系统原始 CJK TTC 面数发生变化，拒绝覆盖。"; return 1; }
  if [ -f "$STATE" ]; then
    ofx_txn_is_ours || { ofx_apply_error "FOREIGN_MOUNT_TRANSACTION" "已有字体覆盖事务不属于 Xiaomi Runtime Overlay；请先从原功能恢复。"; return 1; }
    _rollback=$(sh "$MOUNT_BACKEND" rollback 2>/dev/null)
    case "$_rollback" in *'"ok":true'*) rm -f "$STATE" ;; *) ofx_apply_error "PREVIOUS_OVERLAY_RESTORE_FAILED" "无法先恢复上一版小米覆盖，已停止更新。"; return 1 ;; esac
  else
    [ ! -s "$MODDIR/config/mount-txn" ] || { ofx_apply_error "EXISTING_MOUNT_TRANSACTION" "检测到已有系统字体覆盖事务；为避免覆盖其他字体设置，请先恢复旧事务。"; return 1; }
    for _slot in Roboto-Regular.ttf MiSansL3.otf NotoSansCJK-Regular.ttc; do
      [ ! -e "$MODDIR/system/fonts/$_slot" ] && [ ! -L "$MODDIR/system/fonts/$_slot" ] || {
        ofx_apply_error "EXISTING_MODULE_FONT" "模块目录已有 $_slot，无法确认归属，拒绝覆盖。"; return 1
      }
    done
  fi

  # Unwind any legacy theme-copy font before applying the runtime map.
  # Rollback is idempotent and refuses to overwrite third-party modifications.
  _theme_restore=$(MODDIR="$MODDIR" sh "$MODDIR/mount/backend/theme_copy.sh" rollback 2>/dev/null)
  case "$_theme_restore" in
    *'"ok":true'*) ;;
    *) ofx_apply_error "THEME_COPY_RESTORE_FAILED" "旧主题字体链未能确认恢复，已停止叠加新的系统字体映射。"; return 1 ;;
  esac

  printf 'Roboto-Regular.ttf\tlatin-source.ttf\tsystem\nMiSansL3.otf\tcjk-source.ttf\tsystem\nNotoSansCJK-Regular.ttc\tOmniFont-Xiaomi-CJK.ttc\tsystem\n' > "$WORK/plan.tsv"
  _apply_out=$(OFX_MOUNT_FONTS_DIR="$WORK" sh "$MOUNT_BACKEND" apply "$WORK/plan.tsv" 2>/dev/null)
  case "$_apply_out" in *'"ok":true'*) ;; *) ofx_apply_error "MOUNT_APPLY_FAILED" "systemless overlay 后端拒绝应用；请查看模块日志。"; return 1 ;; esac
  _verify=$(OFX_MOUNT_FONTS_DIR="$WORK" sh "$MOUNT_BACKEND" verify-payload 2>/dev/null)
  case "$_verify" in *'"ok":true'*) ;; *)
    sh "$MOUNT_BACKEND" rollback >/dev/null 2>&1
    ofx_apply_error "PAYLOAD_VERIFY_FAILED" "覆盖文件校验失败，已请求回滚。"
    return 1
    ;;
  esac
  _latin_label=$_latin
  [ "$_latin" = "__OMNIFONT_KEEP_SYSTEM_LATIN__" ] && _latin_label="system-default"
  {
    echo "schema=omnifont.xiaomi-runtime-overlay.v1"
    echo "device=$OFX_DEVICE"
    echo "rom=$OFX_ROM"
    echo "rom_version=$OFX_ROM_VERSION"
    echo "sdk=$OFX_SDK"
    echo "latin=$_latin_label"
    echo "cjk=$_cjk"
    echo "ttc_faces=4"
    echo "preserved_original_ttc=yes"
    echo "replaced_chinese_faces=none"
    echo "preserved_all_oem_ttc_faces=yes"
    echo "hash_latin=$(cksum "$MODDIR/system/fonts/Roboto-Regular.ttf" 2>/dev/null | awk '{print $1 ":" $2}')"
    echo "hash_cjk=$(cksum "$MODDIR/system/fonts/MiSansL3.otf" 2>/dev/null | awk '{print $1 ":" $2}')"
    echo "hash_ttc=$(cksum "$MODDIR/system/fonts/NotoSansCJK-Regular.ttc" 2>/dev/null | awk '{print $1 ":" $2}')"
  } > "$STATE"
  chmod 0600 "$STATE" 2>/dev/null
  printf '{"ok":true,"backend":"xiaomi-runtime-overlay","targets":3,"latin_font":'
  ofx_q "$_latin_label"
  printf ',"cjk_font":'
  ofx_q "$_cjk"
  printf ',"ttc_faces":4,"preserved_original_ttc":true,"replaced_faces":[],"requires_reboot":true,"message":"已原样保留系统 TTC，仅更新所选中文字体入口；请重启检查中文显示。"}\n'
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
