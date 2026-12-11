#!/system/bin/sh
# Source with transaction-state.sh and transaction-stage.sh. Private-store only.
# The caller authenticates evidence and performs external effects. This journal
# records accepted transitions; it never publishes an overlay or mounts files.

ofxt_journal_read() (
  [ "$#" -eq 1 ] || return 1
  file=$1
  [ -f "$file" ] && [ ! -L "$file" ] || return 1
  size=$(wc -c < "$file") || return 1
  [ "$size" -le 512 ] || return 1
  LC_ALL=C awk -F '\t' '
    NR==1 && NF==4 && $1=="omnifont.xiaomi-journal.v1" &&
    $2 ~ /^(stock|staged|publishing|awaiting-boot|mounted|committed|withdrawing|rollback-pending|recovery-required)$/ &&
    $3 ~ /^[a-z0-9]+$/ && length($3)==64 && $3 !~ /[^a-f0-9]/ &&
    $4 ~ /^[a-z0-9]+$/ && length($4)==64 && $4 !~ /[^a-f0-9]/ { print; ok=1 }
    END {exit !(NR==1 && ok)}
  ' "$file"
)

# args: store, expected journal SHA-256 (or absent for explicit initialization),
# event, anchor SHA-256. Anchor identifies a coordinator-owned evidence record.
# Returns the new journal digest; stale callbacks cannot update a changed file.
# Lock left by a killed owner requires reconciliation. A post-rename sync error
# is intentionally not reported as success; the caller must re-read the journal.
ofxt_journal_advance() (
  [ "$#" -eq 4 ] || return 1
  umask 077
  store=$1; expected=$2; event=$3; anchor=$4
  case "$store" in /*) ;; *) return 1 ;; esac
  [ -d "$store" ] && [ ! -L "$store" ] && [ "$(stat -c '%a' "$store")" = 700 ] &&
    [ "$(stat -c '%u' "$store")" = "$(id -u)" ] || return 1
  ofxt_stage_digest "$anchor" || return 1
  case "$event" in initialize-stock|stage|discard-unpublished|publish-intent|published|verified-new-boot|verified-native-rendering|rollback-request|activation-failed|withdrawn|verified-stock-boot|recovery-error) ;; *) return 1 ;; esac
  lock="$store/.journal-lock"
  mkdir "$lock" || return 1
  temp=
  trap '[ -z "$temp" ] || rm -f "$temp"; rmdir "$lock"' EXIT
  trap 'exit 1' HUP INT TERM
  file="$store/journal.tsv"
  if [ "$expected" = absent ]; then
    [ "$event" = initialize-stock ] && [ ! -e "$file" ] && [ ! -L "$file" ] || return 1
    OFXT_NEXT=stock
    parent=$(printf '%064d' 0)
  else
    [ "$event" != initialize-stock ] && ofxt_stage_digest "$expected" || return 1
    row=$(ofxt_journal_read "$file") || return 1
    [ "$(ofxt_stage_hash "$file")" = "$expected" ] || return 1
    tab=$(printf '\t')
    IFS="$tab" read -r schema phase prior prior_anchor <<EOF
$row
EOF
    ofxt_transition "$phase" "$event" || return 1
    parent=$expected
  fi
  temp=$(mktemp "$store/.journal.XXXXXX") || return 1
  printf 'omnifont.xiaomi-journal.v1\t%s\t%s\t%s\n' "$OFXT_NEXT" "$parent" "$anchor" > "$temp" || return 1
  digest=$(ofxt_stage_hash "$temp") || return 1
  sync "$temp" || return 1
  mv -f "$temp" "$file" || return 1
  temp=
  sync "$store" || return 1
  printf '%s\n' "$digest"
)
