#!/system/bin/sh
# Suppress the legacy font engine on K100PM. This does NOT disable the
# manager or prevent its independent scan of already-installed payload files.
ofx_is_k100pm() (
  model=$(printf '%s' "$2" | LC_ALL=C tr '[:lower:]' '[:upper:]')
  case "$1:$model" in songyuan:*|*:M098FE|*:'REDMI K100PM'|*:'REDMI K100 PRO MAX') return 0 ;; esac
  return 1
)

ofx_legacy_boot_allowed() {
  command -v getprop >/dev/null 2>&1 || return 1
  _ofx_device=$(getprop ro.product.device 2>/dev/null) || return 1
  _ofx_model=$(getprop ro.product.model 2>/dev/null) || return 1
  [ -n "$_ofx_device$_ofx_model" ] || return 1
  ! ofx_is_k100pm "$_ofx_device" "$_ofx_model"
}
