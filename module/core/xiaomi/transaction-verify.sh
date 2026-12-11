#!/system/bin/sh
# Exact read-only post-boot checks. Source after transaction-stage.sh.
# Caller must hold the coordinator lock and supply the live certified profile
# and an independently captured provider mount record. No write authority.

# Compare ID plus the entire mountinfo line. A deeper/equal path alone does
# not disambiguate stacked mounts. Kernel fdinfo supplies the visible ID.
ofxt_mount_record() (
  [ "$#" -eq 2 ] || return 1
  case "$2" in ''|0|0*|*[!0-9]*) return 1 ;; esac
  LC_ALL=C awk -v id="$2" '
    $1 == id && NF >= 10 && / - / { record=$0; n++ }
    END { if (n != 1) exit 1; print record }
  ' "$1"
)

# Open the observed file once; derive mount ID and hash from the same fd.
# The caller must bracket the whole capture with trusted process identity
# and independently resolve the canonical path inside that process root.
ofxt_observe_open_file() (
  [ "$#" -eq 1 ] && [ -f "$1" ] && [ ! -L "$1" ] || return 1
  exec 9< "$1" || return 1
  # Android may allow reading fdinfo in the opener but reject reopening
  # a foreign-namespace file via /proc/self/fd. Hash through stdin instead.
  mount_id=; mount_count=0
  while read -r key value rest; do
    case "$key" in mnt_id:) mount_id=$value; mount_count=$((mount_count + 1));; esac
  done </proc/self/fdinfo/9 || return 1
  [ "$mount_count" -eq 1 ] || return 1
  case "$mount_id" in ''|0|0*|*[!0-9]*) return 1 ;; esac
  sum=$(sha256sum <&9) || return 1
  digest=${sum%% *}
  ofxt_stage_digest "$digest" || return 1
  printf '%s %s\n' "$mount_id" "$digest"
)

ofxt_verified_boot() (
  [ "$#" -eq 1 ] || return 1
  context=$1; boot=${context%%:*}; ids=${context#*:}
  case "$ids" in *:*:*) ;; *) return 1 ;; esac
  case "$ids" in *[!0-9:]*|:*|*:|*::*|*:*:*:*) return 1 ;; esac
  case "$boot" in ????????-????-????-????-????????????) ;; *) return 1 ;; esac
  case "$boot" in *[!0-9a-f-]*) return 1 ;; esac
  [ "$(printf '%s' "$boot" | tr -d '-' | wc -c)" -eq 32 ] || return 1
  printf '%s\n' "$boot"
)

# args: staged generation directory, live profile digest, live context
# (boot:pid:start:ns), canonical device path, observed digest, mountinfo file,
# open-file mount ID, exact expected provider mount record from trusted code.
# Success only establishes mounted bytes, never native rendering.
ofxt_verify_mounted() (
  [ "$#" -eq 8 ] || return 1
  staged=$1; live_profile=$2; context=$3; canonical_path=$4; observed=$5
  mountinfo=$6; mount_id=$7; expected_mount_record=$8
  [ -d "$staged" ] && [ ! -L "$staged" ] && [ -f "$staged/manifest.tsv" ] &&
    [ ! -L "$staged/manifest.tsv" ] && [ -f "$staged/payload" ] && [ ! -L "$staged/payload" ] || return 1
  row=$(LC_ALL=C awk -F '\t' 'NR==1 && NF==7 && $0 !~ /[ ]/ {print $1,$2,$3,$4,$5,$6,$7; n++} END {exit !(NR==1 && n==1)}' "$staged/manifest.tsv") || return 1
  IFS=' ' read -r generation profile staged_boot target stock payload face <<EOF
$row
EOF
  [ -n "$generation" ] && [ "${staged##*/}" = "$generation" ] && [ "$face" = 0 ] || return 1
  for digest in "$profile" "$stock" "$payload" "$live_profile" "$observed"; do ofxt_stage_digest "$digest" || return 1; done
  live_boot=${context%%:*}; live_ids=${context#*:}
  case "$live_ids" in *:*:*) ;; *) return 1 ;; esac
  case "$live_ids" in *[!0-9:]*|:*|*:|*::*|*:*:*:*) return 1 ;; esac
  for boot in "$live_boot" "$staged_boot"; do
    case "$boot" in ????????-????-????-????-????????????) ;; *) return 1 ;; esac
    case "$boot" in *[!0-9a-f-]*) return 1 ;; esac
    [ "$(printf '%s' "$boot" | tr -d '-' | wc -c)" -eq 32 ] || return 1
  done
  [ "$live_boot" != "$staged_boot" ] && [ "$live_profile" = "$profile" ] &&
    [ "$canonical_path" = "$target" ] && [ "$observed" = "$payload" ] && [ "$stock" != "$payload" ] || return 1
  [ "$(ofxt_stage_hash "$staged/payload")" = "$payload" ] || return 1
  actual_mount_record=$(ofxt_mount_record "$mountinfo" "$mount_id") || return 1
  [ -n "$expected_mount_record" ] && [ "$actual_mount_record" = "$expected_mount_record" ] || return 1
  LC_ALL=C awk -v target="$target" '
    $5 == "/" || $5 == target || index(target,$5 "/")==1 {found=1}
    END {exit !found}
  ' <<EOF
$actual_mount_record
EOF
)
