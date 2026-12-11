#!/system/bin/sh
# OmniFont background inspection tasks. Read-only commands only.
MODDIR=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
TASKROOT="$MODDIR/config/tasks"
mkdir -p "$TASKROOT" 2>/dev/null
chmod 0700 "$TASKROOT" 2>/dev/null

write_state() {
    printf '%s\n' "$2" > "$TASKROOT/$1/state.tmp" &&
        mv -f "$TASKROOT/$1/state.tmp" "$TASKROOT/$1/state"
}

case "$1" in
    start)
        CMD="$2"; ARG="$3"; ARG2="$4"
        case "$CMD" in inspect|size) ;; *) echo '{"ok":false,"error":"不支持的后台任务"}'; exit 1 ;; esac
        ID="$(date +%s)-$$"
        DIR="$TASKROOT/$ID"
        (umask 077; mkdir "$DIR") 2>/dev/null || { echo '{"ok":false,"error":"任务创建失败，请重试"}'; exit 1; }
        printf '%s' "$CMD" > "$DIR/command"
        printf '%s' "$ARG" > "$DIR/argument"
        printf '%s' "$ARG2" > "$DIR/argument2"
        write_state "$ID" queued
        nohup sh "$MODDIR/bin/task.sh" worker "$ID" >/dev/null 2>&1 </dev/null &
        echo "$!" > "$DIR/pid"
        printf '{"ok":true,"task":"%s","state":"queued"}\n' "$ID"
        ;;
    worker)
        ID="$2"
        case "$ID" in *[!0-9-]*|'') exit 1 ;; esac
        DIR="$TASKROOT/$ID"
        [ -d "$DIR" ] || exit 1
        [ "$(cat "$DIR/state" 2>/dev/null)" = cancelled ] && exit 0
        write_state "$ID" running
        CMD=$(cat "$DIR/command" 2>/dev/null)
        ARG=$(cat "$DIR/argument" 2>/dev/null)
        ARG2=$(cat "$DIR/argument2" 2>/dev/null)
        sh "$MODDIR/bin/omni.sh" "$CMD" "$ARG" "$ARG2" > "$DIR/result.tmp" 2>&1 &
        CHILD=$!
        echo "$CHILD" > "$DIR/child"
        wait "$CHILD"
        RC=$?
        [ "$(cat "$DIR/state" 2>/dev/null)" = cancelled ] && exit 0
        mv -f "$DIR/result.tmp" "$DIR/result" 2>/dev/null
        if [ "$RC" -eq 0 ] && grep -q '"ok":true' "$DIR/result" 2>/dev/null; then
            write_state "$ID" completed
        else
            write_state "$ID" failed
        fi
        ;;
    status)
        ID="$2"
        case "$ID" in *[!0-9-]*|'') echo '{"ok":false,"error":"无效任务编号"}'; exit 1 ;; esac
        DIR="$TASKROOT/$ID"
        [ -d "$DIR" ] || { echo '{"ok":false,"error":"任务不存在"}'; exit 1; }
        STATE=$(cat "$DIR/state" 2>/dev/null)
        case "$STATE" in
            completed|failed)
                RESULT=$(cat "$DIR/result" 2>/dev/null)
                [ -n "$RESULT" ] || RESULT='{"ok":false,"error":"任务无结果"}'
                printf '{"ok":true,"task":"%s","state":"%s","result":%s}\n' "$ID" "$STATE" "$RESULT"
                ;;
            *) printf '{"ok":true,"task":"%s","state":"%s"}\n' "$ID" "${STATE:-queued}" ;;
        esac
        ;;
    cancel)
        ID="$2"
        case "$ID" in *[!0-9-]*|'') echo '{"ok":false,"error":"无效任务编号"}'; exit 1 ;; esac
        DIR="$TASKROOT/$ID"
        [ -d "$DIR" ] || { echo '{"ok":false,"error":"任务不存在"}'; exit 1; }
        CHILD=$(cat "$DIR/child" 2>/dev/null)
        PID=$(cat "$DIR/pid" 2>/dev/null)
        [ -n "$CHILD" ] && kill "$CHILD" 2>/dev/null
        [ -n "$PID" ] && kill "$PID" 2>/dev/null
        write_state "$ID" cancelled
        rm -f "$DIR/result.tmp" 2>/dev/null
        echo '{"ok":true,"cancelled":true}'
        ;;
    *)
        echo '{"ok":false,"error":"未知任务操作"}'
        exit 1
        ;;
esac
