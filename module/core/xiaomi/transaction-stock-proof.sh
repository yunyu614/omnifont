#!/system/bin/sh
# Internal read-only proof of stock bytes after withdrawal. No journal writes.
# Source with stage, publish, verify, journal and withdrawal libraries.
# Caller supplies a trusted baseline and stable system_server observation.
# Args: store, module, generation, anchor, live profile, context before/after,
# expected current journal hash, canonical target, observed hash, mountinfo, mount ID,
# independently expected stock mountinfo record. Success does not prove rendering.
ofxt_verify_stock_after_withdrawal() (
  [ "$#" -eq 13 ] || return 1
  store=$1; module=$2; generation=$3; anchor=$4; live_profile=$5
  before_context=$6; after_context=$7; expected_journal=$8; canonical_path=$9
  shift 9
  observed=$1; mountinfo=$2; mount_id=$3; expected_record=$4
  [ "$before_context" = "$after_context" ] || return 1
  live_boot=$(ofxt_verified_boot "$before_context") || return 1
  ofxt_stage_digest "$expected_journal" || return 1
  journal="$store/journal.tsv"
  row=$(ofxt_journal_read "$journal") || return 1
  [ "$(ofxt_stage_hash "$journal")" = "$expected_journal" ] || return 1
  tab=$(printf '\t')
  IFS="$tab" read -r schema phase previous receipt <<EOF
$row
EOF
  [ "$phase" = rollback-pending ] || return 1
  withdrawal_context=$(ofxt_withdrawal_read "$store" "$receipt" "$anchor") || return 1
  withdrawal_boot=$(ofxt_verified_boot "$withdrawal_context") || return 1
  [ "$live_boot" != "$withdrawal_boot" ] || return 1
  case "$generation" in ''|[!A-Za-z0-9]*|*[!A-Za-z0-9_-]*|stock) return 1 ;; esac
  [ "${#generation}" -le 48 ] || return 1
  ofxt_stage_digest "$anchor" && ofxt_stage_digest "$live_profile" && ofxt_stage_digest "$observed" || return 1
  ofxt_overlay_paths "$store" "$module" "$canonical_path" || return 1
  [ ! -e "$file" ] && [ ! -L "$file" ] || return 1
  staged="$store/$generation"; manifest="$staged/manifest.tsv"
  [ -d "$staged" ] && [ ! -L "$staged" ] && [ -f "$manifest" ] && [ ! -L "$manifest" ] || return 1
  [ "$(wc -c < "$manifest")" -le 1024 ] && [ "$(ofxt_stage_hash "$manifest")" = "$anchor" ] || return 1
  stock=$(LC_ALL=C awk -F '\t' -v gen="$generation" -v profile="$live_profile" -v target="$canonical_path" '
    NR==1 && NF==7 && $1==gen && $2==profile && $4==target && $7=="0" && $5!=$6 {print $5; ok=1}
    END {exit !(NR==1 && ok)}' "$manifest") || return 1
  ofxt_stage_digest "$stock" && [ "$observed" = "$stock" ] || return 1
  record=$(ofxt_mount_record "$mountinfo" "$mount_id") || return 1
  [ -n "$expected_record" ] && [ "$record" = "$expected_record" ] || return 1
  LC_ALL=C awk -v target="$canonical_path" '
    $5 == "/" || $5 == target || index(target,$5 "/")==1 {found=1}
    END {exit !found}
  ' <<EOF
$record
EOF
)
