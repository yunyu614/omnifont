#!/system/bin/sh
# Private single-target staging primitive. Does not install or mount anything.
# Source only. Caller owns the private (0700) store, validates the certified
# device profile and passes an already approved manifest. This code alone does
# not authorize device writes; do not expose manifest inputs directly via CLI.

ofxt_stage_digest() {
  [ "${#1}" -eq 64 ] || return 1
  case "$1" in *[!0-9a-f]*) return 1 ;; esac
}

ofxt_stage_hash() (
  row=$(sha256sum "$1") || return 1
  value=${row%% *}
  ofxt_stage_digest "$value" || return 1
  printf '%s\n' "$value"
)

# Arguments: private store, immutable approved manifest, input font file.
# Manifest TSV is exactly seven fields, one line:
# generation, profile SHA-256, staging boot ID, Android path, stock SHA-256,
# candidate SHA-256, target face. Initially only regular face-zero TTF/OTF.
# A committed rename publishes the private pair, never a manager-visible file.
ofxt_stage_generation() (
  [ "$#" -eq 3 ] || return 1
  umask 077
  store=$1; manifest=$2; source=$3
  case "$store" in /*) ;; *) return 1 ;; esac
  [ -d "$store" ] && [ ! -L "$store" ] && [ "$(stat -c '%a' "$store")" = 700 ] || return 1
  [ "$(stat -c '%u' "$store")" = "$(id -u)" ] || return 1
  [ -f "$manifest" ] && [ ! -L "$manifest" ] && [ -f "$source" ] && [ ! -L "$source" ] || return 1
  size=$(wc -c < "$manifest") || return 1
  [ "$size" -le 1024 ] || return 1
  row=$(LC_ALL=C awk -F '\t' '
    NR == 1 && NF == 7 && $1 ~ /^[A-Za-z0-9][A-Za-z0-9_-]*$/ && length($1) <= 48 &&
      $2 ~ /^[0-9a-f]+$/ && $3 ~ /^[0-9a-f-]+$/ && length($3) == 36 &&
      $5 ~ /^[0-9a-f]+$/ && $6 ~ /^[0-9a-f]+$/ &&
      $4 ~ /^\/(system|system_ext|product)\/fonts\/[A-Za-z0-9][A-Za-z0-9_.+-]*\.(ttf|otf)$/ &&
      $7 == "0" && length($7) == 1 {
        print $1 " " $2 " " $3 " " $4 " " $5 " " $6 " " $7
        valid = 1
      }
    END { exit !(NR == 1 && valid) }
  ' "$manifest") || return 1
  IFS=' ' read -r generation profile boot target stock candidate face <<EOF
$row
EOF
  for digest in "$profile" "$stock" "$candidate"; do ofxt_stage_digest "$digest" || return 1; done
  [ "$stock" != "$candidate" ] || return 1
  case "$boot" in ????????-????-????-????-????????????) ;; *) return 1 ;; esac
  hex_boot=$(printf '%s' "$boot" | tr -d '-')
  [ "${#hex_boot}" -eq 32 ] || return 1
  # The lock is local to staging. A killed owner deliberately leaves a lock;
  # never reuse it implicitly or overwrite a published generation.
  lock="$store/.stage-lock"
  mkdir "$lock" || return 1
  temp=
  trap '[ -z "$temp" ] || { rm -f "$temp/payload" "$temp/manifest.tsv"; rmdir "$temp"; }; rmdir "$lock"' EXIT
  trap 'exit 1' HUP INT TERM
  dest="$store/$generation"
  [ ! -e "$dest" ] && [ ! -L "$dest" ] || return 1
  temp=$(mktemp -d "$store/.stage.XXXXXX") || return 1
  # Copy at most 64 MiB + one byte; the digest is computed on the staged bytes,
  # not on a potentially changing library entry before the copy.
  LC_ALL=C head -c 67108865 "$source" > "$temp/payload" || return 1
  size=$(wc -c < "$temp/payload") || return 1
  [ "$size" -gt 0 ] && [ "$size" -le 67108864 ] || return 1
  [ "$(ofxt_stage_hash "$temp/payload")" = "$candidate" ] || return 1
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$generation" "$profile" "$boot" "$target" "$stock" "$candidate" "$face" > "$temp/manifest.tsv" || return 1
  chmod 0400 "$temp/manifest.tsv" "$temp/payload" || return 1
  sync "$temp/payload" "$temp/manifest.tsv" "$temp" || return 1
  mv "$temp" "$dest" || return 1
  temp=
  # After rename a sync failure is an uncertain outcome: retain the generation
  # for reconciliation and refuse duplicate stage requests rather than retry.
  sync "$store" || return 1
  printf '%s\n' "$generation"
)
