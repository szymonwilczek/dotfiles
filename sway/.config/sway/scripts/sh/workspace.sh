#!/bin/bash
# Independent per-monitor workspaces for Sway
# Each monitor gets its own set of workspaces (1-10)
#
# Usage:
#   workspace.sh switch <N>   - switch to workspace N on focused monitor
#   workspace.sh move <N>     - move container to workspace N on focused monitor
#   workspace.sh next         - switch to next workspace on focused monitor
#   workspace.sh prev         - switch to previous workspace on focused monitor

ACTION="${1:-}"
NUM="${2:-}"

resolve_focused_output() {
    local out
    out=$(swaymsg -t get_outputs | jq -r '.[] | select(.focused) | .name' | head -n 1)
    if [ -z "$out" ]; then
        out=$(swaymsg -t get_workspaces | jq -r '.[] | select(.focused) | .output' | head -n 1)
    fi
    if [ -z "$out" ]; then
        out=$(swaymsg -t get_outputs | jq -r '.[] | select(.active) | .name' | head -n 1)
    fi
    printf '%s' "$out"
}

FOCUSED_OUTPUT=$(resolve_focused_output)
[ -n "$FOCUSED_OUTPUT" ] || exit 1

case "$ACTION" in
    switch)
        [ -n "$NUM" ] || exit 1
        swaymsg workspace "${FOCUSED_OUTPUT}:${NUM}"
        ;;
    move)
        [ -n "$NUM" ] || exit 1
        swaymsg move container to workspace "${FOCUSED_OUTPUT}:${NUM}"
        ;;
    next | prev)
        CURRENT_WS=$(swaymsg -t get_workspaces | jq -r '.[] | select(.focused) | .name' | head -n 1)
        CURRENT_NUM="${CURRENT_WS##*:}"

        if ! [[ "$CURRENT_NUM" =~ ^[0-9]+$ ]]; then
            CURRENT_NUM=1
        fi

        if [ "$ACTION" = "next" ]; then
            NEW_NUM=$((CURRENT_NUM + 1))
            [ "$NEW_NUM" -gt 10 ] && NEW_NUM=1
        else
            NEW_NUM=$((CURRENT_NUM - 1))
            [ "$NEW_NUM" -lt 1 ] && NEW_NUM=10
        fi

        swaymsg workspace "${FOCUSED_OUTPUT}:${NEW_NUM}"
        ;;
    *)
        echo "Usage: $0 [switch|move|next|prev] [number]" >&2
        exit 1
        ;;
esac
