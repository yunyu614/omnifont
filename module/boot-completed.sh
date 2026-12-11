#!/system/bin/sh
# KernelSU / APatch boot-completed callback. Other managers may ignore this file.
MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=$(pwd)
export MODDIR
OFV4_PROBE_GUARD_STATE_PATH="$MODDIR/config/boot-state"
export OFV4_PROBE_GUARD_STATE_PATH
. "$MODDIR/core/v4/boot-probe.sh" 2>/dev/null
ofv4_probe_record boot-completed-entry
ofv4_probe_font_snapshot boot-completed
exit 0
