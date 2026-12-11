#!/system/bin/sh
# Internal coordinator, not a CLI. Source state/stage/journal/publish/verify/withdrawal first.
# Caller authenticates the provider and has excluded provider snapshots.
# This deliberately supports only stock -> one overlay -> stock.
ofxt_coordinate_overlay() (
  [ "$#" -eq 6 ] || [ "$#" -eq 7 ] || return 1
  store=$1; module=$2; generation=$3; expected=$4; operation=$5; live_profile=$6
  live_context=${7:-}
  case "$generation" in ''|[!A-Za-z0-9]*|*[!A-Za-z0-9_-]*|stock) return 1 ;; esac
  [ "${#generation}" -le 48 ] || return 1
  ofxt_stage_digest "$expected" && ofxt_stage_digest "$live_profile" || return 1
  case "$store" in /*) ;; *) return 1 ;; esac
  [ -d "$store" ] && [ ! -L "$store" ] && [ "$(stat -c '%a:%u' "$store")" = "700:$(id -u)" ] || return 1
  lock="$store/.coordinator-lock"
  mkdir "$lock" || return 1
  trap 'rmdir "$lock"' EXIT
  trap 'exit 1' HUP INT TERM
  journal="$store/journal.tsv"
  staged="$store/$generation"
  manifest="$staged/manifest.tsv"
  [ -d "$staged" ] && [ ! -L "$staged" ] && [ -f "$manifest" ] && [ ! -L "$manifest" ] || return 1
  [ "$(wc -c < "$manifest")" -le 1024 ] || return 1
  anchor=$(ofxt_stage_hash "$manifest") || return 1
  row=$(LC_ALL=C awk -F '\t' -v gen="$generation" '
    NR==1 && NF==7 && $0 !~ /[ ]/ && $1==gen && $7=="0" {print $2,$4,$6; ok=1}
    END {exit !(NR==1 && ok)}' "$manifest") || return 1
  IFS=' ' read -r profile target candidate <<EOF
$row
EOF
  [ "$live_profile" = "$profile" ] && ofxt_stage_digest "$candidate" || return 1
  row=$(ofxt_journal_read "$journal") || return 1
  [ "$(ofxt_stage_hash "$journal")" = "$expected" ] || return 1
  tab=$(printf '\t')
  IFS="$tab" read -r schema phase previous current_anchor <<EOF
$row
EOF
  next_anchor=$anchor
  case "$phase" in
    withdrawing|publishing|awaiting-boot|mounted|committed)
      kind=publication
      [ "$phase" != withdrawing ] || kind=withdrawal
      recorded_context=$(ofxt_operation_read "$store" "$current_anchor" "$anchor" "$kind") || return 1
      if [ "$phase" = withdrawing ] || [ "$phase" = publishing ]; then
        [ "$(ofxt_verified_boot "$live_context")" = "$(ofxt_verified_boot "$recorded_context")" ] || return 1
      fi
      next_anchor=$current_anchor ;;
    *) [ "$current_anchor" = "$anchor" ] || return 1 ;;
  esac
  case "$operation:$phase" in
    publish:staged)
      next_anchor=$(ofxt_operation_record "$store" "$anchor" "$live_context" publication) || return 1
      rev=$(ofxt_journal_advance "$store" "$expected" publish-intent "$next_anchor") || return 1
      result=$(ofxt_publish_one "$store" "$module" "$target" absent "$generation" "$anchor") || return 1
      event=published ;;
    withdraw:awaiting-boot|withdraw:mounted|withdraw:committed)
      next_anchor=$(ofxt_withdrawal_record "$store" "$anchor" "$live_context") || return 1
      rev=$(ofxt_journal_advance "$store" "$expected" rollback-request "$next_anchor") || return 1
      result=$(ofxt_publish_one "$store" "$module" "$target" "$candidate" stock absent) || return 1
      event=withdrawn ;;
    reconcile:publishing|reconcile:withdrawing)
      # Confirm only the already-completed effect. Never replay a write or
      # unlink another file to make the on-disk state match the journal.
      ofxt_overlay_paths "$store" "$module" "$target" || return 1
      if [ "$phase" = publishing ]; then
        [ -f "$file" ] && [ ! -L "$file" ] &&
          [ "$(stat -c '%a:%u' "$file")" = "644:$(id -u)" ] &&
          [ "$(ofxt_stage_hash "$file")" = "$candidate" ] || return 1
        sync "$file" || return 1
        event=published; result=overlay-pending-reboot
      else
        [ ! -e "$file" ] && [ ! -L "$file" ] || return 1
        event=withdrawn; result=stock-pending-reboot
      fi
      sync "$parent" || return 1
      rev=$expected ;;
    *) return 1 ;;
  esac
  # A failure after intent is not replayed. Only an explicit reconciliation
  # with matching bytes (or confirmed absence) can advance the journal.
  rev=$(ofxt_journal_advance "$store" "$rev" "$event" "$next_anchor") || return 1
  printf '%s %s\n' "$result" "$rev"
)
