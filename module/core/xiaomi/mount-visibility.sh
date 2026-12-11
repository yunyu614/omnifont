#!/system/bin/sh
# Read-only proof probe for the system_server mount namespace.
# It never mounts, copies, edits, or removes system font files.
MODDIR=${MODDIR:-$(cd -- "$(dirname -- "$0")/../.." 2>/dev/null && pwd)}
export MODDIR
OFX_TEST_SOURCE_ONLY=1 . "$MODDIR/core/xiaomi/profile.sh"

PROC_ROOT=${OFX_PROC_ROOT:-/proc}
PID=${OFX_SYSTEM_SERVER_PID:-}
if [ -z "$PID" ] && command -v pidof >/dev/null 2>&1; then
  PID=$(pidof system_server 2>/dev/null | awk '{print $1}')
fi
case "$PID" in ''|*[!0-9]*) PID= ;; esac

_json_bool() { [ "$1" = 1 ] && printf true || printf false; }
_file_hash() {
  if [ -f "$1" ] && [ -r "$1" ]; then ofx_sha "$1"; return; fi
  if [ -e "$1" ] || [ -L "$1" ]; then printf inaccessible; else printf missing; fi
}

printf '{"schema":"omnifont.system-server-mount-evidence.v1","read_only":true,'
printf '"proc_root":'; ofx_q "$PROC_ROOT"
printf ',"system_server_pid":'
if [ -n "$PID" ]; then printf '%s' "$PID"; else printf 'null'; fi

if [ -z "$PID" ] || [ ! -d "$PROC_ROOT/$PID" ]; then
  printf ',"status":"system_server-not-found","self_mount_namespace":'
  ofx_q "$(readlink "$PROC_ROOT/self/ns/mnt" 2>/dev/null)"
  printf '%s\n' ',"server_mount_namespace":null,"same_mount_namespace":null,"mountinfo_status":"unavailable","font_files":[]}'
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
          mp=="/data" || mp=="/data/system/theme/fonts") print $0
    }
  ' "$MOUNTINFO" 2>/dev/null | while IFS= read -r ENTRY; do
    [ "$FIRST_ENTRY" = 1 ] || printf ','
    FIRST_ENTRY=0
    ofx_q "$ENTRY"
  done
fi
printf '],"font_files":['
FIRST=1
for NAME in Roboto-Regular.ttf MiSansVF.ttf MiSansVF_Overlay.ttf MiSansTCVF.ttf MiSansL3.otf NotoSansCJK-Regular.ttc NotoSerifCJK-Regular.ttc; do
  SERVER_FILE="$PROC_ROOT/$PID/root/system/fonts/$NAME"
  SERVER_RESOLVED="$SERVER_FILE"
  PAYLOAD="$MODDIR/system/fonts/$NAME"
  LINK_TARGET=$(readlink "$SERVER_FILE" 2>/dev/null || true)
  # Resolve absolute symlinks inside the target process root, not the
  # collector's root. Follow a bounded chain to avoid loops.
  _resolve_i=0
  _resolve_link="$LINK_TARGET"
  while [ -n "$_resolve_link" ] && [ "$_resolve_i" -lt 8 ]; do
    case "$_resolve_link" in
      /*) SERVER_RESOLVED="$PROC_ROOT/$PID/root$_resolve_link" ;;
      *) SERVER_RESOLVED="$(dirname "$SERVER_RESOLVED")/$_resolve_link" ;;
    esac
    _resolve_i=$((_resolve_i + 1))
    _resolve_link=$(readlink "$SERVER_RESOLVED" 2>/dev/null || true)
  done
  if [ "$SERVER_ROOT_ACCESS" = readable ]; then SERVER_HASH=$(_file_hash "$SERVER_RESOLVED"); else SERVER_HASH=$SERVER_ROOT_ACCESS; fi
  PAYLOAD_HASH=$(_file_hash "$PAYLOAD")
  VISIBLE=0
  [ "$SERVER_HASH" != missing ] && [ "$SERVER_HASH" != unavailable ] && [ "$SERVER_HASH" != inaccessible ] && VISIBLE=1
  MATCH=0
  [ "$VISIBLE" = 1 ] && [ "$PAYLOAD_HASH" != missing ] && [ "$PAYLOAD_HASH" != unavailable ] && [ "$PAYLOAD_HASH" != inaccessible ] && [ "$SERVER_HASH" = "$PAYLOAD_HASH" ] && MATCH=1
  [ "$FIRST" = 1 ] || printf ','
  FIRST=0
  printf '{"name":'; ofx_q "$NAME"
  printf ',"server_visible":'; _json_bool "$VISIBLE"
  printf ',"symlink_target":'
  if [ -n "$LINK_TARGET" ]; then ofx_q "$LINK_TARGET"; else printf null; fi
  printf ',"resolved_server_path":'; ofx_q "$SERVER_RESOLVED"
  printf ',"server_file_status":'; ofx_q "$SERVER_HASH"
  printf ',"server_sha256":'
  if [ "$VISIBLE" = 1 ]; then ofx_q "$SERVER_HASH"; else printf null; fi
  printf ',"module_payload_status":'; ofx_q "$PAYLOAD_HASH"
  printf ',"module_payload_sha256":'
  case "$PAYLOAD_HASH" in missing|inaccessible|unavailable) printf null ;; *) ofx_q "$PAYLOAD_HASH" ;; esac
  printf ',"payload_matches_server_view":'; _json_bool "$MATCH"
  printf '}'
done
printf '%s\n' ']}'
