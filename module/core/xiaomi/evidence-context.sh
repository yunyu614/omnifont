#!/system/bin/sh
# Read-only boot/process observation. Matching endpoints are not atomic proof.
# Emit a token only for a complete Linux boot ID + system_server identity.
ofxe_context() (
  root=$1; pid=$2
  case "$pid" in ''|0|0*|*[!0-9]*) return 1 ;; esac
  boot=$(tr -d '\n' < "$root/sys/kernel/random/boot_id") || return 1
  case "$boot" in ????????-????-????-????-????????????) ;; *) return 1 ;; esac
  case "$boot" in *[!0-9a-f-]*) return 1 ;; esac
  ns=$(readlink "$root/$pid/ns/mnt") || return 1
  case "$ns" in 'mnt:['*']') ;; *) return 1 ;; esac
  inode=${ns#'mnt:['}; inode=${inode%']'}
  case "$inode" in ''|*[!0-9]*) return 1 ;; esac
  # comm may contain a space or closing parenthesis; strip through the last
  # delimiter before extracting original field 22 (starttime).
  statline=$(sed -n '1p' "$root/$pid/stat") || return 1
  case "$statline" in "$pid (system_server) "*) ;; *) return 1 ;; esac
  start=$(printf '%s\n' "${statline##*) }" | awk '{print $20}')
  case "$start" in ''|*[!0-9]*) return 1 ;; esac
  printf '%s:%s:%s:%s\n' "$boot" "$pid" "$start" "$inode"
)

# Resolve each ancestor inside the process root, including absolute Android
# partition symlinks. The proc root itself is the trusted lookup boundary.
ofxe_resolve_in_root() (
  root=$1; rest=${2#/}; resolved=; hops=0; steps=0
  case "$2" in /*) ;; *) return 1 ;; esac
  while [ -n "$rest" ]; do
    steps=$((steps + 1)); [ "$steps" -le 128 ] || return 1
    part=${rest%%/*}
    case "$rest" in */*) rest=${rest#*/} ;; *) rest= ;; esac
    case "$part" in
      ''|.) continue ;;
      ..) resolved=${resolved%/*}; continue ;;
    esac
    if [ -L "$root$resolved/$part" ]; then
      hops=$((hops + 1)); [ "$hops" -le 16 ] || return 1
      target=$(readlink "$root$resolved/$part") || return 1
      case "$target" in /*) resolved=; target=${target#/} ;; esac
      rest="$target${rest:+/$rest}"
    else
      resolved="$resolved/$part"
    fi
  done
  printf '%s\n' "${resolved:-/}"
)

ofxe_pid() (
  command -v pidof >/dev/null 2>&1 || return 1
  pid=$(pidof system_server 2>/dev/null) || return 1
  case "$pid" in ''|0|0*|*[!0-9]*) return 1 ;; esac
  printf '%s\n' "$pid"
)
