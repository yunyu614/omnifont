#!/system/bin/sh
# OmniFont Xiaomi Edition - read-only device/profile and runtime font inventory.
# This script never changes system fonts, XML, mounts, or theme state.
MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/../.." 2>/dev/null && pwd)}
export MODDIR

OFX_ROOT=${OFX_ROOT:-/data/adb/omnifont}
OFX_MAX_DUMP_BYTES=${OFX_MAX_DUMP_BYTES:-1048576}

ofx_prop() { getprop "$1" 2>/dev/null | head -n 1 | tr -d '\r'; }
ofx_json() {
  printf '%s' "$1" | awk '{
    if (NR > 1) printf "\\n";
    gsub(/\\/, "\\\\"); gsub(/"/, "\\\""); gsub(/\r/, "\\r"); gsub(/\t/, "\\t");
    printf "%s", $0
  }'
}
ofx_q() { printf '"%s"' "$(ofx_json "$1")"; }
ofx_sha() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" 2>/dev/null | awk '{print $1}'
  elif command -v toybox >/dev/null 2>&1; then toybox sha256sum "$1" 2>/dev/null | awk '{print $1}'
  else echo unavailable; fi
}
ofx_detect() {
  OFX_BRAND=$(ofx_prop ro.product.brand | tr '[:upper:]' '[:lower:]')
  OFX_MANUFACTURER=$(ofx_prop ro.product.manufacturer | tr '[:upper:]' '[:lower:]')
  OFX_DEVICE=$(ofx_prop ro.product.device)
  OFX_MODEL=$(ofx_prop ro.product.model)
  OFX_HYPEROS=$(ofx_prop ro.mi.os.version.name)
  OFX_MIUI=$(ofx_prop ro.miui.ui.version.name)
  OFX_SDK=$(ofx_prop ro.build.version.sdk)
  OFX_ANDROID=$(ofx_prop ro.build.version.release)
  OFX_INCREMENTAL=$(ofx_prop ro.build.version.incremental)
  OFX_FINGERPRINT=$(ofx_prop ro.build.fingerprint)
  OFX_MOD_DEVICE=$(ofx_prop ro.product.mod_device)
  OFX_ROM=unsupported
  OFX_ROM_VERSION=unknown
  OFX_ROM_EVIDENCE=none
  case "$OFX_BRAND:$OFX_MANUFACTURER" in
    xiaomi:*|redmi:*|*:xiaomi) ;;
    *) OFX_ROM=unsupported; OFX_ROM_EVIDENCE=not-xiaomi-device ;;
  esac
  if [ "$OFX_ROM_EVIDENCE" != not-xiaomi-device ]; then
    if [ -n "$OFX_HYPEROS" ]; then
      OFX_ROM=hyperos
      OFX_ROM_VERSION=$OFX_HYPEROS
      OFX_ROM_EVIDENCE=ro.mi.os.version.name
      [ -n "$OFX_MIUI" ] && OFX_ROM_EVIDENCE=ro.mi.os.version.name+legacy-miui-compat-property
    elif [ -n "$OFX_MIUI" ]; then
      OFX_ROM=miui
      OFX_ROM_VERSION=$OFX_MIUI
      OFX_ROM_EVIDENCE=ro.miui.ui.version.name
    elif [ -f /system/etc/fonts.xml ]; then
      OFX_ROM=unknown-xiaomi
      OFX_ROM_EVIDENCE=xiaomi-brand-without-known-rom-property
    fi
  fi
  case "$OFX_SDK" in ''|*[!0-9]*) OFX_SDK=0 ;; esac
}
ofx_manager() {
  . "$MODDIR/core/v4/manager-detect.sh" 2>/dev/null
  ofv4_detect_manager
  OFX_MANAGER=${OFV4_MANAGER:-unknown}
  OFX_MANAGER_VERSION=${OFV4_MANAGER_VERSION:-unknown}
  OFX_MANAGER_CONFIDENCE=${OFV4_MANAGER_CONFIDENCE:-none}
  OFX_MANAGER_CAPABILITY=$(MODDIR="$MODDIR" sh "$MODDIR/engine/adapter.sh" capability 2>/dev/null)
}
ofx_runtime_dump() {
  OFX_RUNTIME_STATUS=unavailable
  OFX_RUNTIME_DUMP=
  if [ -n "${OFX_RUNTIME_DUMP_FILE:-}" ] && [ -r "$OFX_RUNTIME_DUMP_FILE" ]; then
    _d=$(cat "$OFX_RUNTIME_DUMP_FILE" 2>/dev/null)
    _rc=$?
  else
    command -v cmd >/dev/null 2>&1 || { OFX_RUNTIME_STATUS=cmd-unavailable; return; }
    command -v timeout >/dev/null 2>&1 || { OFX_RUNTIME_STATUS=timeout-unavailable; return; }
    _d=$(timeout 3 cmd font dump 2>/dev/null)
    _rc=$?
  fi
  [ "$_rc" -eq 0 ] || { OFX_RUNTIME_STATUS=command-failed; return; }
  _bytes=$(printf '%s' "$_d" | wc -c | tr -d ' ')
  case "$_bytes" in ''|*[!0-9]*) _bytes=0 ;; esac
  if [ "$_bytes" -gt "$OFX_MAX_DUMP_BYTES" ]; then
    OFX_RUNTIME_STATUS=too-large
    OFX_RUNTIME_DUMP=$(printf '%s\n' "$_d" | head -c "$OFX_MAX_DUMP_BYTES")
    return
  fi
  [ -n "$_d" ] || { OFX_RUNTIME_STATUS=empty; return; }
  OFX_RUNTIME_STATUS=observed
  OFX_RUNTIME_DUMP=$_d
}
ofx_config_inventory() {
  OFX_CONFIGS=
  for _f in \
    /system/etc/fonts.xml /system/etc/font_fallback.xml /system/etc/fonts_customization.xml \
    /system_ext/etc/fonts.xml /system_ext/etc/font_fallback.xml /system_ext/etc/fonts_customization.xml \
    /product/etc/fonts.xml /product/etc/font_fallback.xml /product/etc/fonts_customization.xml \
    /product/etc/mi_fonts_customization.xml \
    /system_ext/etc/hyper_fonts.xml /product/etc/hyper_fonts.xml \
    /system/etc/hyper_fonts.xml /vendor/etc/fonts.xml; do
    [ -f "$_f" ] || continue
    _h=$(ofx_sha "$_f")
    OFX_CONFIGS="${OFX_CONFIGS}${OFX_CONFIGS:+
}$_f|$_h"
  done
}
ofx_paths() {
  OFX_DIRS=
  for _d in /system/fonts /system_ext/fonts /product/fonts /vendor/fonts /odm/fonts /mi_ext/fonts /data/fonts/files /data/system/theme/fonts; do
    [ -d "$_d" ] && OFX_DIRS="${OFX_DIRS}${OFX_DIRS:+
}$_d"
  done
}
ofx_report() {
  ofx_detect
  ofx_manager
  ofx_config_inventory
  ofx_paths
  ofx_runtime_dump
  _runtime_bytes=$(printf '%s' "$OFX_RUNTIME_DUMP" | wc -c | tr -d ' ')
  _runtime_hash=$(printf '%s' "$OFX_RUNTIME_DUMP" | cksum 2>/dev/null | awk '{print $1 ":" $2}')
  _mount_ns=$(readlink /proc/self/ns/mnt 2>/dev/null)
  _mounts=$(awk '$5=="/system/fonts" || $5=="/system_ext/fonts" || $5=="/product/fonts" || $5=="/vendor/fonts" || $5=="/mi_ext/fonts" {if(n++)printf ";";printf "%s",$5}' /proc/self/mountinfo 2>/dev/null)
  _provider=none
  if [ -L /data/adb/metamodule ]; then _provider=$(readlink -f /data/adb/metamodule 2>/dev/null); fi
  printf '{"schema":"omnifont.xiaomi-profile.v1","read_only":true,'
  printf '"supported_rom":%s,"rom":' "$([ "$OFX_ROM" = hyperos ] || [ "$OFX_ROM" = miui ] && echo true || echo false)"
  ofx_q "$OFX_ROM"; printf ',"rom_version":'; ofx_q "$OFX_ROM_VERSION"
  printf ',"rom_evidence":'; ofx_q "$OFX_ROM_EVIDENCE"
  printf ',"device":{"brand":'; ofx_q "$OFX_BRAND"; printf ',"manufacturer":'; ofx_q "$OFX_MANUFACTURER"
  printf ',"device":'; ofx_q "$OFX_DEVICE"; printf ',"model":'; ofx_q "$OFX_MODEL"
  printf ',"mod_device":'; ofx_q "$OFX_MOD_DEVICE"; printf ',"sdk":%s,"android":' "$OFX_SDK"; ofx_q "$OFX_ANDROID"
  printf ',"incremental":'; ofx_q "$OFX_INCREMENTAL"; printf ',"fingerprint":'; ofx_q "$OFX_FINGERPRINT"; printf '},'
  printf '"manager":{"name":'; ofx_q "$OFX_MANAGER"; printf ',"version":'; ofx_q "$OFX_MANAGER_VERSION"
  printf ',"confidence":'; ofx_q "$OFX_MANAGER_CONFIDENCE"; printf '},'
  printf '"manager_capability":'
  case "$OFX_MANAGER_CAPABILITY" in \{*) printf '%s' "$OFX_MANAGER_CAPABILITY" ;; *) printf 'null' ;; esac
  printf ',"mount":{"namespace":'; ofx_q "$_mount_ns"; printf ',"provider":'; ofx_q "$_provider"; printf ',"observed_font_mountpoints":'; ofx_q "$_mounts"; printf '},'
  printf '"config_files":['
  _first=1
  printf '%s\n' "$OFX_CONFIGS" | while IFS='|' read -r _p _h; do
    [ -n "$_p" ] || continue
    [ "$_first" = 1 ] || printf ','
    printf '{"path":'; ofx_q "$_p"; printf ',"sha256":'; ofx_q "$_h"; printf '}'
    _first=0
  done
  printf '],"font_directories":['
  _first=1
  printf '%s\n' "$OFX_DIRS" | while IFS= read -r _d; do
    [ -n "$_d" ] || continue
    [ "$_first" = 1 ] || printf ','
    ofx_q "$_d"
    _first=0
  done
  printf '],"runtime_font_config":{"status":'; ofx_q "$OFX_RUNTIME_STATUS"
  printf ',"bytes":%s,"cksum":' "${_runtime_bytes:-0}"; ofx_q "$_runtime_hash"
  printf ',"text":'
  if [ -n "$OFX_RUNTIME_DUMP" ]; then ofx_q "$OFX_RUNTIME_DUMP"; else printf 'null'; fi
  printf '}}\n'
}
ofx_plan() {
  ofx_detect
  if [ "$OFX_ROM" != hyperos ] && [ "$OFX_ROM" != miui ]; then
    printf '{"schema":"omnifont.xiaomi-plan.v1","ok":false,"writable":false,"code":"UNSUPPORTED_OR_UNKNOWN_XIAOMI_ROM","message":"仅支持已识别的 MIUI / HyperOS；当前环境只允许只读诊断。","targets":[]}'
    return 0
  fi
  ofx_runtime_dump
  if [ "$OFX_RUNTIME_STATUS" != observed ]; then
    printf '{"schema":"omnifont.xiaomi-plan.v1","ok":false,"writable":false,"code":"RUNTIME_CONFIG_UNAVAILABLE","message":"无法取得完整 FontManagerService 运行时配置，拒绝生成写入计划。","targets":[]}'
    return 0
  fi
  # This planner is intentionally advisory until target paths, face indexes,
  # cmap/weight compatibility, provider mount timing and rollback are verified.
  _entries=$(printf '%s\n' "$OFX_RUNTIME_DUMP" | awk '
    /^  Named Family / { family=$0; next }
    /^  Fallback Family / { family=$0; next }
    /style = FontStyle/ {
      group=""
      if (family ~ /Named Family \(sans-serif\)/) group="latin-default"
      else if (family ~ /lang="zh"/) group="cjk-generic"
      else if (family ~ /lang="zh-Hans"/) group="cjk-simplified"
      else if (family ~ /lang="zh-Hant/) group="cjk-traditional"
      else if (family ~ /lang="ja"/) group="japanese"
      else if (family ~ /lang="ko"/) group="korean"
      if (group == "") next
      line=$0
      weight="400"; if (match(line,/weight=[0-9]+/)) { weight=substr(line,RSTART,RLENGTH); sub(/^weight=/,"",weight) }
      slant="0"; if (match(line,/slant=[0-9]+/)) { slant=substr(line,RSTART,RLENGTH); sub(/^slant=/,"",slant) }
      path=line; sub(/^.*path = /,"",path); sub(/, (axes|index|fallback|rev).*/,"",path)
      if (path !~ /^\/(system|product|system_ext|vendor|odm|mi_ext)\/fonts\//) next
      idx="-"; if (match(line,/index = [0-9]+/)) { idx=substr(line,RSTART,RLENGTH); sub(/^index = /,"",idx) }
      axes="-"; if (match(line,/axes = [^,]+/)) { axes=substr(line,RSTART,RLENGTH); sub(/^axes = /,"",axes) }
      print group "\t" family "\t" weight "\t" slant "\t" path "\t" idx "\t" axes
    }
  ' | head -100)
  _count=$(printf '%s\n' "$_entries" | awk 'NF{n++}END{print n+0}')
  _xml_files=${OFX_XML_MAP_FILES:-}
  if [ -z "$_xml_files" ]; then
    # Inventory known Android font configuration locations across partitions.
    # Keep this list explicit: do not recursively traverse mounted system trees.
    for _xf in \
      /system/etc/fonts.xml /system/etc/font_fallback.xml /system/etc/fonts_customization.xml /system/etc/hyper_fonts.xml \
      /system_ext/etc/fonts.xml /system_ext/etc/font_fallback.xml /system_ext/etc/fonts_customization.xml /system_ext/etc/hyper_fonts.xml \
      /product/etc/fonts.xml /product/etc/font_fallback.xml /product/etc/fonts_customization.xml /product/etc/mi_fonts_customization.xml /product/etc/hyper_fonts.xml \
      /vendor/etc/fonts.xml /vendor/etc/font_fallback.xml /vendor/etc/fonts_customization.xml /vendor/etc/hyper_fonts.xml \
      /odm/etc/fonts.xml /odm/etc/font_fallback.xml /odm/etc/fonts_customization.xml /odm/etc/hyper_fonts.xml \
      /mi_ext/etc/fonts.xml /mi_ext/etc/font_fallback.xml /mi_ext/etc/fonts_customization.xml /mi_ext/etc/hyper_fonts.xml; do
      [ -r "$_xf" ] && _xml_files="$_xml_files $_xf"
    done
  fi
  _xml_status=unavailable
  _xml_tmp=
  if [ -n "$_xml_files" ] && [ -r "$MODDIR/core/xiaomi/xml-map.sh" ]; then
    if command -v mktemp >/dev/null 2>&1; then
      _xml_tmp=$(mktemp "${TMPDIR:-/tmp}/omnifont-xml.XXXXXX" 2>/dev/null) || _xml_tmp=$(mktemp /data/local/tmp/omnifont-xml.XXXXXX 2>/dev/null) || _xml_tmp=
    fi
    if [ -n "$_xml_tmp" ]; then
      if sh "$MODDIR/core/xiaomi/xml-map.sh" scan $_xml_files > "$_xml_tmp" 2>/dev/null; then
        _xml_status=observed
      else
        # Discard any partial JSON emitted before a scanner/input error.
        _xml_status=failed
        : > "$_xml_tmp"
      fi
    else
      _xml_status=unavailable
    fi
  fi
  printf '{"schema":"omnifont.xiaomi-plan.v1","ok":true,"writable":false,"code":"ADVISORY_ONLY",'
  printf '"rom":'; ofx_q "$OFX_ROM"; printf ',"runtime_status":'; ofx_q "$OFX_RUNTIME_STATUS"
  printf ',"xml_mapping_status":'; ofx_q "$_xml_status"
  printf ',"xml_families":'
  if [ "$_xml_status" = observed ]; then
    cat "$_xml_tmp"
  else
    printf '[]'
  fi
  [ -n "$_xml_tmp" ] && rm -f "$_xml_tmp"
  printf ','
  printf '"candidate_count":%s,"blocked_reason":' "$_count"
  ofx_q "尚未证明候选字体的 cmap、字重、斜体、TTC face index、共享引用关系及当前管理器的启动挂载时序；当前版本只生成建议，不执行写入。"
  printf ',"candidates":['
  _first=1
  _tab=$(printf '\t')
  printf '%s\n' "$_entries" | while IFS="$_tab" read -r _group _family _weight _slant _path _idx _axes; do
    [ -n "$_path" ] || continue
    [ "$_first" = 1 ] || printf ','
    printf '{"group":'; ofx_q "$_group"
    printf ',"family":'; ofx_q "$_family"
    printf ',"weight":%s,"slant":%s' "${_weight:-400}" "${_slant:-0}"
    printf ',"path":'; ofx_q "$_path"
    printf ',"ttc_index":'
    case "$_idx" in ''|-) printf 'null' ;; *[!0-9]*) printf 'null' ;; *) printf '%s' "$_idx" ;; esac
    printf ',"axes":'; ofx_q "$_axes"
    printf ',"status":"needs-validation"}'
    _first=0
  done
  printf ']}\n'
}
if [ "${OFX_TEST_SOURCE_ONLY:-0}" != 1 ]; then
  case "${1:-report}" in
    detect) ofx_detect; printf '%s\n' "$OFX_ROM" ;;
    report) ofx_report ;;
    plan) ofx_plan ;;
    *) echo '{"ok":false,"error":"usage: profile.sh detect|report|plan"}'; exit 2 ;;
  esac
fi
