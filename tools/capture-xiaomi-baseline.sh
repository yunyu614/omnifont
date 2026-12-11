#!/system/bin/sh
# Run from an already-authorized Android root shell. Reads state; stdout only.
# No mounts, service restarts, font writes, or temporary files.
set -u
LC_ALL=C; export LC_ALL
if [ "$(id -u)" != 0 ]; then printf '%s\n' 'Root required for system_server mount evidence.' >&2; exit 1; fi
boot_id() { tr -d '\n' </proc/sys/kernel/random/boot_id; }
server_identity() (
  pid=$(pidof system_server) || exit 1
  case "$pid" in ''|*[!0-9]*) exit 1 ;; esac
  ns=$(readlink "/proc/$pid/ns/mnt") || exit 1
  line=$(sed -n '1p' "/proc/$pid/stat") || exit 1
  case "$line" in "$pid (system_server) "*) ;; *) exit 1 ;; esac
  start=$(printf '%s\n' "${line##*) }" | awk '{print $20}')
  case "$start" in ''|*[!0-9]*) exit 1 ;; esac
  printf '%s %s %s\n' "$pid" "$start" "$ns"
)
# Read mount ID and digest through the same opened inode. This does not
# infer the visible layer from mountpoint ordering when mounts are stacked.
observe_file() (
  exec 9< "$1" || exit 1
  mount_id=; mount_count=0
  if [ -r /proc/self/fdinfo/9 ]; then
    while read -r key value rest; do
      case "$key" in mnt_id:) mount_id=$value; mount_count=$((mount_count + 1));; esac
    done </proc/self/fdinfo/9
  fi
  sum=$(sha256sum <&9) || exit 1
  digest=${sum%% *}
  case "$digest" in *[!0-9a-f]*) exit 1 ;; esac
  [ "${#digest}" -eq 64 ] || exit 1
  printf 'SHA256 %s %s\n' "$digest" "$2"
  [ "$mount_count" -eq 1 ] || exit 0
  case "$mount_id" in ''|0|0*|*[!0-9]*) exit 0 ;; esac
  printf 'FD_MOUNT %s %s\n' "$mount_id" "$2"
)
boot_before=$(boot_id) || exit 1
[ -n "$boot_before" ] || exit 1
server_before=$(server_identity) || exit 1
pid=${server_before%% *}
view="/proc/$pid/root"
printf 'OMNIFONT_XIAOMI_BASELINE_V1\nBEGIN boot=%s server=%s\n' "$boot_before" "$server_before"
for prop in ro.build.fingerprint ro.product.device ro.product.model ro.build.version.sdk ro.mi.os.version.incremental ro.build.version.incremental; do
  printf 'PROP %s=%s\n' "$prop" "$(getprop "$prop")"
done
printf 'METAMODULE %s\n' "$(readlink /data/adb/metamodule 2>/dev/null || true)"
for meta in /data/adb/metamodule/module.prop /data/adb/modules/hybrid_mount/module.prop /data/adb/modules/omnifont/module.prop; do
  [ ! -r "$meta" ] || awk -v file="$meta" '/^(id|version|versionCode)=/ { print "MODULE " file " " $0 }' "$meta"
done
capture() {
  label=$1; shift
  printf 'BEGIN %s\n' "$label"
  # The trailing marker is emitted only after cmd returns success. A reader
  # must reject a section without it, including truncation and timeouts.
  { timeout 5 cmd font "$@" 2>/dev/null && printf '\nCMD_SUCCESS %s\n' "$label"; } | head -c 1048576
  printf '\nEND %s\n' "$label"
}
capture font-status status
capture service-font-config dump
capture sans-serif-chain dump sans-serif
printf '%s\n' 'BEGIN server-mountinfo'
awk '$5=="/" || $5 ~ /^\/(system|system_ext|product|data)(\/|$)/' "/proc/$pid/mountinfo" || exit 1
printf '%s\n' 'END server-mountinfo'
for path in /system/etc/fonts.xml /system/etc/font_fallback.xml /system_ext/etc/hyper_fonts.xml /system_ext/etc/hyper_font_fallback.xml /product/etc/mi_fonts_customization.xml /product/etc/fonts_customization.xml /product/fonts/MiSansVF.ttf /product/fonts/MiSansTCVF.ttf /product/fonts/MiSansL3.otf /system/fonts/MiSansVF.ttf /system/fonts/MiSansL3.otf /system/fonts/MiSansVF_Overlay.ttf /system/fonts/NotoSansCJK-Regular.ttc /data/system/theme/fonts/Roboto-Regular.ttf /data/system/fonts/theme_webview/Roboto-Regular.ttf; do
  # Do not dereference absolute links in an unrelated mount namespace.
  # Inspect path components from the root down so we never traverse an alias.
  alias=$(IFS=/; set -f; set -- ${path#/}; prefix=; for part do
    prefix="$prefix/$part"
    if [ -L "$view$prefix" ]; then printf '%s %s' "$prefix" "$(readlink "$view$prefix")"; break; fi
  done)
  if [ -n "$alias" ]; then
    printf 'SKIP_LINK %s %s\n' "$path" "$alias"
  elif [ -f "$view$path" ] && [ -r "$view$path" ]; then
    observe_file "$view$path" "$path" || printf 'UNAVAILABLE %s\n' "$path"
  else
    printf 'UNAVAILABLE %s\n' "$path"
  fi
done
server_after=$(server_identity) || exit 1
boot_after=$(boot_id) || exit 1
if [ "$boot_before" != "$boot_after" ] || [ "$server_before" != "$server_after" ]; then
  printf '%s\n' 'INVALID context-changed'; exit 1
fi
printf 'END boot=%s server=%s\n' "$boot_after" "$server_after"
