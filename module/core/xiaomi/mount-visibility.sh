#!/system/bin/sh
# Read-only proof probe for the system_server mount namespace.
# It never mounts, copies, edits, or removes system font files.
MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/../.." 2>/dev/null && pwd)}
export MODDIR
OFX_TEST_SOURCE_ONLY=1 . "$MODDIR/core/xiaomi/profile.sh"

. "$MODDIR/core/xiaomi/evidence-context.sh" || exit 1
. "$MODDIR/core/xiaomi/transaction-stage.sh" || exit 1
. "$MODDIR/core/xiaomi/transaction-verify.sh" || exit 1
PROC_ROOT=${OFX_PROC_ROOT:-/proc}
PID=${OFX_SYSTEM_SERVER_PID:-$(ofxe_pid)}
case "$PID" in ''|0|0*|*[!0-9]*) PID= ;; esac
CONTEXT_BEFORE=$(ofxe_context "$PROC_ROOT" "$PID" 2>/dev/null) || CONTEXT_BEFORE=

_json_bool() { [ "$1" = 1 ] && printf true || printf false; }
_file_hash() {
  if [ -f "$1" ] && [ -r "$1" ]; then
    _digest=$(ofx_sha "$1")
    if _is_sha256 "$_digest"; then printf '%s' "$_digest"; else printf unavailable; fi
  elif [ -e "$1" ] || [ -L "$1" ]; then printf inaccessible; else printf missing; fi
}
_is_sha256() {
  [ "${#1}" -eq 64 ] || return 1
  case "$1" in *[!0-9a-f]*) return 1 ;; esac
}

printf '{"schema":"omnifont.system-server-mount-evidence.v1","read_only":true,'
printf '"proc_root":'; ofx_q "$PROC_ROOT"
printf ',"system_server_pid":'
if [ -n "$PID" ]; then printf '%s' "$PID"; else printf 'null'; fi

if [ -z "$PID" ] || [ ! -d "$PROC_ROOT/$PID" ]; then
  printf ',"status":"system_server-not-found","self_mount_namespace":'
  ofx_q "$(readlink "$PROC_ROOT/self/ns/mnt" 2>/dev/null)"
  printf '%s\n' ',"server_mount_namespace":null,"same_mount_namespace":null,"mountinfo_status":"unavailable","font_files":[],"partition_font_files":[]}'
  exit 0
fi

SELF_NS=$(readlink "$PROC_ROOT/self/ns/mnt" 2>/dev/null)
SERVER_NS=$(readlink "$PROC_ROOT/$PID/ns/mnt" 2>/dev/null)
SAME=unknown
if [ -n "$SELF_NS" ] && [ -n "$SERVER_NS" ]; then
  [ "$SELF_NS" = "$SERVER_NS" ] && SAME=1 || SAME=0
fi
MOUNTINFO="$PROC_ROOT/$PID/mountinfo"
MOUNT_STATUS=unavailable
[ -r "$MOUNTINFO" ] && MOUNT_STATUS=observed
SERVER_FONT_ROOT="$PROC_ROOT/$PID/root/system/fonts"
SERVER_ROOT_ACCESS=unavailable
if [ -d "$SERVER_FONT_ROOT" ] && [ -r "$SERVER_FONT_ROOT" ]; then
  SERVER_ROOT_ACCESS=readable
elif [ -e "$PROC_ROOT/$PID/root" ] || [ -L "$PROC_ROOT/$PID/root" ]; then
  SERVER_ROOT_ACCESS=inaccessible
fi

printf ',"status":"observed","self_mount_namespace":'; ofx_q "$SELF_NS"
printf ',"server_mount_namespace":'; ofx_q "$SERVER_NS"
printf ',"same_mount_namespace":'
case "$SAME" in 1) printf true ;; 0) printf false ;; *) printf null ;; esac
printf ',"mountinfo_status":'; ofx_q "$MOUNT_STATUS"
printf ',"server_font_root_access":'; ofx_q "$SERVER_ROOT_ACCESS"
printf ',"font_mountpoints":['
if [ -r "$MOUNTINFO" ]; then
  awk '
    $5=="/system" || $5=="/system/fonts" ||
    $5=="/system_ext" || $5=="/system_ext/fonts" ||
    $5=="/product" || $5=="/product/fonts" ||
    $5=="/vendor" || $5=="/vendor/fonts" ||
    $5=="/odm" || $5=="/odm/fonts" ||
    $5=="/mi_ext" || $5=="/mi_ext/fonts" {
      if (n++) printf ","
      gsub(/\\040/," ",$5); gsub(/\\011/,"\\t",$5)
      printf "\"%s\"", $5
    }
  ' "$MOUNTINFO" 2>/dev/null
fi
printf '],"mountinfo_entries":['
FIRST_ENTRY=1
if [ -r "$MOUNTINFO" ]; then
  awk '
    {
      sep=index($0," - ")
      left=(sep ? substr($0,1,sep-1) : $0)
      split(left,a," ")
      mp=a[5]
      if (mp=="/system" || mp=="/system/fonts" ||
          mp=="/system_ext" || mp=="/system_ext/fonts" ||
          mp=="/product" || mp=="/product/fonts" ||
          mp=="/vendor" || mp=="/vendor/fonts" ||
          mp=="/odm" || mp=="/odm/fonts" ||
          mp=="/mi_ext" || mp=="/mi_ext/fonts" ||
          mp ~ /^\/(system|system_ext|product|vendor|odm|mi_ext)\/fonts\// ||
          mp=="/" || mp=="/data" || mp=="/data/system" || mp=="/data/system/theme" ||
          mp=="/data/system/fonts" ||
          mp ~ /^\/data\/system\/(theme\/fonts|fonts\/theme_webview)(\/|$)/) print $0
    }
  ' "$MOUNTINFO" 2>/dev/null | while IFS= read -r ENTRY; do
    [ "$FIRST_ENTRY" = 1 ] || printf ','
    FIRST_ENTRY=0
    ofx_q "$ENTRY"
  done
fi
printf '],"font_files":['
_font_row() {
  NAME=$1
  PART=$2
  case "$PART" in
    theme) DEVICE_FILE="/data/system/theme/fonts/$NAME"; PAYLOAD= ;;
    webview) DEVICE_FILE="/data/system/fonts/theme_webview/$NAME"; PAYLOAD= ;;
    system) DEVICE_FILE="/system/fonts/$NAME"; PAYLOAD="$MODDIR$DEVICE_FILE" ;;
    *) DEVICE_FILE="/$PART/fonts/$NAME"; PAYLOAD="$MODDIR/system$DEVICE_FILE" ;;
  esac
  ROOT_VIEW="$PROC_ROOT/$PID/root"
  CANONICAL=$(ofxe_resolve_in_root "$ROOT_VIEW" "$DEVICE_FILE") || CANONICAL=
  SERVER_RESOLVED="$ROOT_VIEW$CANONICAL"
  # Resolve parent separately before displaying a diagnostic leaf alias.
  PARENT=$(ofxe_resolve_in_root "$ROOT_VIEW" "${DEVICE_FILE%/*}") || PARENT=
  LINK_TARGET=
  [ -z "$PARENT" ] || LINK_TARGET=$(readlink "$ROOT_VIEW$PARENT/$NAME" 2>/dev/null || true)
  FILE_MOUNT_ID=; FILE_MOUNT_RECORD=
  if [ -z "$CANONICAL" ]; then
    SERVER_HASH=unresolved-link
  elif [ -d "$ROOT_VIEW" ]; then
    OBSERVATION=$(ofxt_observe_open_file "$SERVER_RESOLVED" 2>/dev/null) || OBSERVATION=
    if [ -n "$OBSERVATION" ]; then
      SERVER_HASH=${OBSERVATION#* }; FILE_MOUNT_ID=${OBSERVATION%% *}
      FILE_MOUNT_RECORD=$(ofxt_mount_record "$MOUNTINFO" "$FILE_MOUNT_ID" 2>/dev/null) || FILE_MOUNT_RECORD=
    else
      # Compatibility diagnostics can still show the hash, but without a
      # descriptor mount ID the result is never adequate to verify activation.
      SERVER_HASH=$(_file_hash "$SERVER_RESOLVED")
    fi
    AFTER_PATH=$(ofxe_resolve_in_root "$ROOT_VIEW" "$DEVICE_FILE") || AFTER_PATH=
    if [ "$CANONICAL" != "$AFTER_PATH" ]; then
      SERVER_HASH=unstable-path; FILE_MOUNT_ID=; FILE_MOUNT_RECORD=
    fi
  else
    SERVER_HASH=inaccessible
  fi
  PAYLOAD_HASH=not-applicable
  [ -z "$PAYLOAD" ] || PAYLOAD_HASH=$(_file_hash "$PAYLOAD")
  VISIBLE=0; MATCH=0
  _is_sha256 "$SERVER_HASH" && VISIBLE=1
  [ "$VISIBLE" = 1 ] && [ "$SERVER_HASH" = "$PAYLOAD_HASH" ] && MATCH=1
  [ "$FIRST" = 1 ] || printf ','
  FIRST=0
  printf '{"name":'; ofx_q "$NAME"
  printf ',"partition":'; ofx_q "$PART"
  printf ',"device_path":'; ofx_q "$DEVICE_FILE"
  printf ',"server_visible":'; _json_bool "$VISIBLE"
  printf ',"symlink_target":'
  if [ -n "$LINK_TARGET" ]; then ofx_q "$LINK_TARGET"; else printf null; fi
  printf ',"canonical_device_path":'
  if [ -n "$CANONICAL" ]; then ofx_q "$CANONICAL"; else printf null; fi
  printf ',"resolved_server_path":'; ofx_q "$SERVER_RESOLVED"
  printf ',"open_file_mount_id":'
  if [ -n "$FILE_MOUNT_ID" ]; then printf '%s' "$FILE_MOUNT_ID"; else printf null; fi
  printf ',"open_file_mount_record":'
  if [ -n "$FILE_MOUNT_RECORD" ]; then ofx_q "$FILE_MOUNT_RECORD"; else printf null; fi
  printf ',"server_file_status":'; ofx_q "$SERVER_HASH"
  printf ',"server_sha256":'
  if [ "$VISIBLE" = 1 ]; then ofx_q "$SERVER_HASH"; else printf null; fi
  printf ',"module_payload_status":'; ofx_q "$PAYLOAD_HASH"
  printf ',"module_payload_sha256":'
  case "$PAYLOAD_HASH" in missing|inaccessible|unavailable|not-applicable) printf null ;; *) ofx_q "$PAYLOAD_HASH" ;; esac
  printf ',"payload_matches_server_view":'; _json_bool "$MATCH"
  printf '}'
}
# Keep legacy system rows available for current WebUI clients; other partition
# observations are distinct even if they contain identically named files.
FIRST=1
for name in Roboto-Regular.ttf MiSansVF.ttf MiSansVF_Overlay.ttf MiSansTCVF.ttf MiSansL3.otf NotoSansCJK-Regular.ttc NotoSerifCJK-Regular.ttc; do
  _font_row "$name" system
done
printf '],"partition_font_files":['
FIRST=1
for partition in product system_ext vendor odm mi_ext; do
  for name in MiSansVF.ttf MiSansTCVF.ttf MiSansL3.otf NotoSansCJK-Regular.ttc NotoSerifCJK-Regular.ttc; do
    _font_row "$name" "$partition"
  done
done
_font_row Roboto-Regular.ttf theme
_font_row Roboto-Regular.ttf webview
CONTEXT_AFTER=$(ofxe_context "$PROC_ROOT" "$PID" 2>/dev/null) || CONTEXT_AFTER=
printf '],"observation_context":'
if [ -n "$CONTEXT_BEFORE" ] && [ "$CONTEXT_BEFORE" = "$CONTEXT_AFTER" ]; then
  ofx_q "$CONTEXT_BEFORE"
else
  printf null
fi
printf '%s\n' '}'
