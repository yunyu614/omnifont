#!/system/bin/sh
# Source with stage and verify libraries. Call under the coordinator lock.
# A typed receipt binds the manifest to the boot in which an operation starts.
ofxt_operation_read() (
  [ "$#" -eq 4 ] || return 1
  store=$1; receipt=$2; manifest=$3; kind=$4
  case "$kind" in publication|withdrawal) ;; *) return 1 ;; esac
  ofxt_stage_digest "$receipt" && ofxt_stage_digest "$manifest" || return 1
  path="$store/$kind-$receipt.tsv"
  [ -f "$path" ] && [ ! -L "$path" ] && [ "$(wc -c < "$path")" -le 256 ] || return 1
  [ "$(ofxt_stage_hash "$path")" = "$receipt" ] || return 1
  context=$(LC_ALL=C awk -F '\t' -v manifest="$manifest" -v schema="omnifont.xiaomi-$kind.v1" '
    NR==1 && NF==3 && $1==schema && $2==manifest {print $3; ok=1}
    END {exit !(NR==1 && ok)}' "$path") || return 1
  ofxt_verified_boot "$context" >/dev/null || return 1
  printf '%s\n' "$context"
)

ofxt_operation_record() (
  [ "$#" -eq 4 ] || return 1
  umask 077
  store=$1; manifest=$2; context=$3; kind=$4
  case "$kind" in publication|withdrawal) ;; *) return 1 ;; esac
  ofxt_stage_digest "$manifest" && ofxt_verified_boot "$context" >/dev/null || return 1
  temp=$(mktemp "$store/.$kind.XXXXXX") || return 1
  trap 'rm -f "$temp"' EXIT
  trap 'exit 1' HUP INT TERM
  printf 'omnifont.xiaomi-%s.v1\t%s\t%s\n' "$kind" "$manifest" "$context" > "$temp" || return 1
  receipt=$(ofxt_stage_hash "$temp") || return 1
  path="$store/$kind-$receipt.tsv"
  if [ ! -e "$path" ] && [ ! -L "$path" ]; then
    chmod 0400 "$temp" && sync "$temp" && ln -T "$temp" "$path" || return 1
  fi
  [ "$(ofxt_operation_read "$store" "$receipt" "$manifest" "$kind")" = "$context" ] && sync "$path" && sync "$store" || return 1
  printf '%s\n' "$receipt"
)

ofxt_withdrawal_read() { ofxt_operation_read "$@" withdrawal; }
ofxt_withdrawal_record() { ofxt_operation_record "$@" withdrawal; }
