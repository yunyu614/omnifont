#!/system/bin/sh
# Internal boot proof coordinator. No mount, rendering, or device authorizations.
# Source with stage, state, journal, verify, publish, stock-proof and withdrawal.
# Args: store, module root, generation, manifest digest, expected journal digest,
# live profile digest, context before/after, canonical device path, observed SHA,
# mountinfo, descriptor mount ID, independently expected mount record.
ofxt_accept_boot_proof() (
  [ "$#" -eq 13 ] || return 1
  store=$1; module=$2; generation=$3; anchor=$4; expected=$5; profile=$6
  before=$7; after=$8; target=$9
  shift 9
  observed=$1; mountinfo=$2; mount_id=$3; record=$4
  case "$store" in /*) ;; *) return 1 ;; esac
  [ -d "$store" ] && [ ! -L "$store" ] && [ "$(stat -c '%a:%u' "$store")" = "700:$(id -u)" ] || return 1
  case "$generation" in ''|[!A-Za-z0-9]*|*[!A-Za-z0-9_-]*|stock) return 1 ;; esac
  [ "${#generation}" -le 48 ] || return 1
  ofxt_stage_digest "$anchor" && ofxt_stage_digest "$expected" || return 1
  [ "$before" = "$after" ] && ofxt_verified_boot "$before" >/dev/null || return 1
  lock="$store/.coordinator-lock"
  umask 077
  mkdir "$lock" || return 1
  trap 'rmdir "$lock"' EXIT
  trap 'exit 1' HUP INT TERM
  journal="$store/journal.tsv"
  row=$(ofxt_journal_read "$journal") || return 1
  [ "$(ofxt_stage_hash "$journal")" = "$expected" ] || return 1
  tab=$(printf '\t')
  IFS="$tab" read -r schema phase previous current_anchor <<EOF
$row
EOF
  case "$phase" in
    awaiting-boot)
      publication=$(ofxt_operation_read "$store" "$current_anchor" "$anchor" publication) || return 1
      published_boot=$(ofxt_verified_boot "$publication") || return 1
      observed_boot=$(ofxt_verified_boot "$before") || return 1
      [ "$published_boot" != "$observed_boot" ] || return 1
      staged="$store/$generation"
      [ "$(ofxt_stage_hash "$staged/manifest.tsv")" = "$anchor" ] || return 1
      ofxt_overlay_paths "$store" "$module" "$target" || return 1
      [ -f "$file" ] && [ ! -L "$file" ] && [ "$(ofxt_stage_hash "$file")" = "$observed" ] || return 1
      ofxt_verify_mounted "$staged" "$profile" "$before" "$target" "$observed" "$mountinfo" "$mount_id" "$record" || return 1
      event=verified-new-boot ;;
    rollback-pending)
      ofxt_verify_stock_after_withdrawal "$store" "$module" "$generation" "$anchor" "$profile" "$before" "$after" "$expected" "$target" "$observed" "$mountinfo" "$mount_id" "$record" || return 1
      event=verified-stock-boot ;;
    *) return 1 ;;
  esac
  ofxt_journal_advance "$store" "$expected" "$event" "$current_anchor"
)
