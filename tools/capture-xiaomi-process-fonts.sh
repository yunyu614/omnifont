#!/system/bin/sh
# Read-only capture for check-xiaomi-process-fonts.cjs. Run in Android root.
set -eu
LC_ALL=C; export LC_ALL
[ "$(id -u)" = 0 ] || exit 1
[ "$#" = 1 ] || exit 2
target=$1
printf '%s\n' "$target" | awk 'NR==1 && /^\/(system|system_ext|product)\/fonts\/[A-Za-z0-9][A-Za-z0-9_.+-]*\.(ttf|otf|ttc)$/ {ok=1} END {exit !(ok && NR==1)}' || exit 2
identity() {
  line=$(sed -n '1p' "/proc/$1/stat") || return 1
  start=$(printf '%s\n' "${line##*) }" | awk '{print $20}')
  ns=$(readlink "/proc/$1/ns/mnt") || return 1
  case "$start" in ''|*[!0-9]*) return 1 ;; esac
  case "$ns" in 'mnt:['*']') ;; *) return 1 ;; esac
  printf '%s %s\n' "$start" "$ns"
}
observe() (
  view=/proc/$1/root
  # Refuse aliases, including ancestor links, rather than accidentally
  # dereferencing them in the collector's mount namespace.
  IFS=/; set -f; set -- ${target#/}; unset IFS
  path=$view
  for part do
    path="$path/$part"
    [ ! -L "$path" ] || return 1
  done
  [ -f "$path" ] || return 1
  exec 9< "$path" || return 1
  mid=; count=0
  while read -r key value rest; do
    case "$key" in mnt_id:) mid=$value; count=$((count + 1));; esac
  done < /proc/self/fdinfo/9
  [ "$count" = 1 ] || return 1
  case "$mid" in ''|0*|*[!0-9]*) return 1 ;; esac
  sum=$(sha256sum <&9) || return 1
  hash=${sum%% *}
  [ "${#hash}" = 64 ] || return 1
  case "$hash" in *[!0-9a-f]*) return 1 ;; esac
  printf 'FONT %s %s %s\n' "$target" "$mid" "$hash"
)
boot=$(tr -d '\n' </proc/sys/kernel/random/boot_id)
printf '%s\n' "$boot" | awk '/^[0-9a-f-]+$/ && length($0)==36 {ok=1} END {exit !ok}' || exit 1
printf 'BOOT %s\n' "$boot"
for name in system_server com.android.systemui com.android.settings; do
  pid=$(pidof "$name") || continue
  case "$pid" in ''|0*|*[!0-9]*) continue ;; esac
  before=$(identity "$pid") || continue
  printf 'BEGIN %s %s %s\n' "$name" "$pid" "${before#* }"
  if row=$(observe "$pid"); then
    printf '%s\n' "$row"
    fields=${row% *}; mid=${fields##* }
    awk -v id="$mid" '$1==id {for(i=7;i<=NF;i++) if ($i=="-" && i+3<=NF) {print $5,$(i+1),$(i+2); break}}' "/proc/$pid/mountinfo" || exit 1
  fi
  # Stop before emitting any more sections on PID reuse or namespace drift.
  [ "$pid" = "$(pidof "$name")" ] && [ "$before" = "$(identity "$pid")" ] || exit 1
  printf 'STABLE %s\n' "$name"
done
[ "$boot" = "$(tr -d '\n' </proc/sys/kernel/random/boot_id)" ] || exit 1
printf 'END_BOOT %s\n' "$boot"
