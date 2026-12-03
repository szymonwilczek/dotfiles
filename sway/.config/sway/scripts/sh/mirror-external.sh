#!/bin/sh
# Mirror the primary laptop output onto all active external outputs via wl-mirror.
set -eu

ACTION="${1:-start}"
INTERNAL="${2:-eDP-1}"

stop_mirrors() {
    pkill -x wl-mirror 2>/dev/null || true
}

start_mirrors() {
    command -v wl-mirror >/dev/null 2>&1 || exit 0
    command -v swaymsg >/dev/null 2>&1 || exit 0
    command -v jq >/dev/null 2>&1 || exit 0

    stop_mirrors
    sleep 0.4

    EXTERNALS=$(swaymsg -t get_outputs | jq -r --arg int "$INTERNAL" '.[] | select(.active and .name != $int) | .name')
    [ -n "$EXTERNALS" ] || exit 0

    for EXT in $EXTERNALS; do
        wl-mirror --fullscreen-output "$EXT" "$INTERNAL" >/dev/null 2>&1 &
    done

    sleep 0.2
    swaymsg "focus output $INTERNAL" >/dev/null 2>&1 || true
}

case "$ACTION" in
    start)
        start_mirrors
        ;;
    stop)
        stop_mirrors
        ;;
    toggle)
        if pgrep -x wl-mirror >/dev/null 2>&1; then
            stop_mirrors
        else
            start_mirrors
        fi
        ;;
    *)
        echo "Usage: $0 [start|stop|toggle] [internal-output]" >&2
        exit 1
        ;;
esac
