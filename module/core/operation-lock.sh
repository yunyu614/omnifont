#!/system/bin/sh
# Shared serialization lock for font configuration and mount transactions.
# The lock is a directory so acquisition is atomic on Android filesystems.

omni_lock_acquire() {
    OMNI_LOCK_DIR=${OMNI_LOCK_DIR:-$MODDIR/config/.operation-lock}
    export OMNI_LOCK_DIR
    mkdir -p "$(dirname "$OMNI_LOCK_DIR")" 2>/dev/null || return 1

    if mkdir "$OMNI_LOCK_DIR" 2>/dev/null; then
        printf '%s\n' "$$" > "$OMNI_LOCK_DIR/pid" || {
            rm -rf "$OMNI_LOCK_DIR" 2>/dev/null
            return 1
        }
        _boot_id=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
        [ -n "$_boot_id" ] || _boot_id=$(getprop ro.boot.boot_id 2>/dev/null)
        printf '%s\n' "$_boot_id" > "$OMNI_LOCK_DIR/boot-id" 2>/dev/null
        return 0
    fi

    _owner=$(cat "$OMNI_LOCK_DIR/pid" 2>/dev/null)
    _owner_boot=$(cat "$OMNI_LOCK_DIR/boot-id" 2>/dev/null)
    _this_boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
    [ -n "$_this_boot" ] || _this_boot=$(getprop ro.boot.boot_id 2>/dev/null)

    # A live owner in the same boot means another task is working. Fail fast;
    # never queue a second apply behind a possibly stuck mount transaction.
    if [ -n "$_owner" ] && kill -0 "$_owner" 2>/dev/null && \
       { [ -z "$_owner_boot" ] || [ -z "$_this_boot" ] || [ "$_owner_boot" = "$_this_boot" ]; }; then
        return 1
    fi

    # Reclaim only a lock whose owner is gone or belongs to a previous boot.
    rm -rf "$OMNI_LOCK_DIR" 2>/dev/null
    mkdir "$OMNI_LOCK_DIR" 2>/dev/null || return 1
    printf '%s\n' "$$" > "$OMNI_LOCK_DIR/pid" || {
        rm -rf "$OMNI_LOCK_DIR" 2>/dev/null
        return 1
    }
    printf '%s\n' "$_this_boot" > "$OMNI_LOCK_DIR/boot-id" 2>/dev/null
    return 0
}

omni_lock_release() {
    [ -n "${OMNI_LOCK_DIR:-}" ] || return 0
    _owner=$(cat "$OMNI_LOCK_DIR/pid" 2>/dev/null)
    [ "$_owner" = "$$" ] && rm -rf "$OMNI_LOCK_DIR" 2>/dev/null
    return 0
}
