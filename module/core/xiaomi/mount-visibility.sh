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
  [ -f "$1" ] || { printf missing; return; }
  ofx_sha "$1"
}

printf '{"schema":"omnifont.system-server-mount-evidence.v1","read_only":true,'
printf '"proc_root":'; ofx_q "$PROC_ROOT"
printf ',"system_server_pid":'
if [ -n "$PID" ]; then printf '%s' "$PID"; else printf 'null'; fi

if [ -z "$PID" ] || [ ! -d "$PROC_ROOT/$PID" ]; then
  printf ',"status":"system_server-not-found","self_mount_namespace":'
  ofx_q "$(readlink "$PROC_ROOT/self/ns/mnt" 2>/dev/null)"
  printf ',"server_mount_namespace":null,"same_mount_namespace":null,"mountinfo_status":"unavailable","font_files":[]}
'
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

printf ',"status":"observed","self_mount_namespace":'; ofx_q "$SELF_NS"
printf ',"server_mount_namespace":'; ofx_q "$SERVER_NS"
printf ',"same_mount_namespace":'
case "$SAME" in 1) printf true ;; 0) printf false ;; *) printf null ;; esac
printf ',"mountinfo_status":'; ofx_q "$MOUNT_STATUS"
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
printf '],"font_files":['
FIRST=1
for NAME in Roboto-Regular.ttf MiSansL3.otf NotoSansCJK-Regular.ttc; do
  SERVER_FILE="$PROC_ROOT/$PID/root/system/fonts/$NAME"
  PAYLOAD="$MODDIR/system/fonts/$NAME"
  SERVER_HASH=$(_file_hash "$SERVER_FILE")
  PAYLOAD_HASH=$(_file_hash "$PAYLOAD")
  VISIBLE=0
  [ "$SERVER_HASH" != missing ] && [ "$SERVER_HASH" != unavailable ] && VISIBLE=1
  MATCH=0
  [ "$VISIBLE" = 1 ] && [ "$PAYLOAD_HASH" != missing ] && [ "$SERVER_HASH" = "$PAYLOAD_HASH" ] && MATCH=1
  [ "$FIRST" = 1 ] || printf ','
  FIRST=0
  printf '{"name":'; ofx_q "$NAME"
  printf ',"server_visible":'; _json_bool "$VISIBLE"
  printf ',"server_sha256":'; ofx_q "$SERVER_HASH"
  printf ',"module_payload_sha256":'; ofx_q "$PAYLOAD_HASH"
  printf ',"payload_matches_server_view":'; _json_bool "$MATCH"
  printf '}'
done
printf ']}
'
