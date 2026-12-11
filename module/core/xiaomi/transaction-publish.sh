#!/system/bin/sh
# Internal single-file publication primitive. NOT an apply command.
# Caller must authenticate the profile, hold the coordinator lock, persist
# its intent, and guarantee that the provider cannot snapshot during changes.
# Source with transaction-stage.sh. No theme writes, mounts or reboot calls.

# Set canonical store, module, parent and file for caller-local use.
ofxt_overlay_paths() {
  store=$1; module=$2; target=$3
  case "$store:$module" in /*:/*) ;; *) return 1 ;; esac
  # Use canonical roots so we cannot accidentally publish into either the
  # device partition or a subtree exposed to the manager as temp files.
  store=$(realpath "$store") || return 1
  module=$(realpath "$module") || return 1
  for root in "$module" "$store"; do
    case "$root/" in //|/system/*|/product/*|/system_ext/*|/vendor/*|/odm/*|/mi_ext/*|/data/system/*) return 1 ;; esac
  done
  case "$store/" in "$module/"*) return 1 ;; esac
  case "$module/" in "$store/"*) return 1 ;; esac
  [ -d "$store" ] && [ "$(stat -c '%a:%u' "$store")" = "700:$(id -u)" ] || return 1
  [ -d "$module" ] || return 1
  printf '%s\n' "$target" | LC_ALL=C awk '
    NR==1 && /^\/(system|system_ext|product)\/fonts\/[A-Za-z0-9][A-Za-z0-9_.+-]*\.(ttf|otf)$/ {ok=1}
    END {exit !(NR==1 && ok)}' || return 1
  case "$target" in /system/*) relative=$target ;; *) relative=/system$target ;; esac
  parent="$module${relative%/*}"
  # Do not create or follow unknown provider path components.
  [ -d "$parent" ] && [ "$(realpath "$parent")" = "$parent" ] || return 1
  file="$module$relative"
}

# Args: private store, module root, Android path, expected overlay hash (or
# absent), desired staged generation (or stock to remove the owned overlay),
# expected manifest hash (or absent for stock). Stock never writes OEM files.
ofxt_publish_one() (
  [ "$#" -eq 6 ] || return 1
  umask 077
  store=$1; module=$2; target=$3; before=$4; generation=$5; anchor=$6
  ofxt_overlay_paths "$store" "$module" "$target" || return 1
  if [ "$before" = absent ]; then
    [ ! -e "$file" ] && [ ! -L "$file" ] || return 1
  else
    ofxt_stage_digest "$before" && [ -f "$file" ] && [ ! -L "$file" ] &&
      [ "$(ofxt_stage_hash "$file")" = "$before" ] || return 1
  fi
  if [ "$generation" = stock ]; then
    [ "$anchor" = absent ] && [ "$before" != absent ] || return 1
    rm -f "$file" && [ ! -e "$file" ] && [ ! -L "$file" ] && sync "$parent" || return 1
    printf '%s\n' 'stock-pending-reboot'
    exit 0
  fi
  case "$generation" in ''|[!A-Za-z0-9]*|*[!A-Za-z0-9_-]*) return 1 ;; esac
  [ "${#generation}" -le 48 ] && ofxt_stage_digest "$anchor" || return 1
  staged="$store/$generation"
  [ -d "$staged" ] && [ ! -L "$staged" ] && [ -f "$staged/manifest.tsv" ] &&
    [ ! -L "$staged/manifest.tsv" ] && [ -f "$staged/payload" ] && [ ! -L "$staged/payload" ] || return 1
  [ "$(wc -c < "$staged/manifest.tsv")" -le 1024 ] && [ "$(ofxt_stage_hash "$staged/manifest.tsv")" = "$anchor" ] || return 1
  digest=$(LC_ALL=C awk -F '\t' -v gen="$generation" -v target="$target" '
    NR==1 && NF==7 && $1==gen && $4==target && $7=="0" {print $6; ok=1}
    END {exit !(NR==1 && ok)}' "$staged/manifest.tsv") || return 1
  ofxt_stage_digest "$digest" || return 1
  # An existing slot must be withdrawn in a separate, journaled step.
  [ "$before" = absent ] || return 1
  temp=$(mktemp "$store/.publish.XXXXXX") || return 1
  trap 'rm -f "$temp"' EXIT
  trap 'exit 1' HUP INT TERM
  head -c 67108865 "$staged/payload" > "$temp" || return 1
  size=$(wc -c < "$temp") || return 1
  [ "$size" -gt 0 ] && [ "$size" -le 67108864 ] && [ "$(ofxt_stage_hash "$temp")" = "$digest" ] || return 1
  chmod 0644 "$temp" && sync "$temp" || return 1
  # ln has no cross-filesystem fallback, partial publication or clobber.
  ln -T "$temp" "$file" || return 1
  sync "$parent" || return 1
  printf '%s\n' 'overlay-pending-reboot'
)
