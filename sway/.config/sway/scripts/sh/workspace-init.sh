#!/bin/bash
# Initialize per-monitor independent workspaces
# Cleans up Sway's default plain-numbered workspaces (1, 2, 3...)
# and migrates any windows on them to proper OUTPUT:1 workspaces

sleep 0.3

OUTPUTS=$(swaymsg -t get_outputs | jq -r '.[] | select(.active) | .name')

# ensure each active output has its :1 workspace
for OUTPUT in $OUTPUTS; do
    swaymsg "focus output $OUTPUT" >/dev/null 2>&1 || true
    swaymsg "workspace \"${OUTPUT}:1\"" >/dev/null 2>&1 || true
done

# clean up any plain-numbered or outputless workspaces left by sway's defaults
BAD_WS=$(swaymsg -t get_workspaces | jq -r '.[] | select(.name | test("^:?[0-9]+$")) | .name + "|" + .output')

for ENTRY in $BAD_WS; do
    WS_NAME="${ENTRY%%|*}"
    WS_OUTPUT="${ENTRY##*|}"
    TARGET_WS="${WS_OUTPUT}:1"
    [ -n "$WS_OUTPUT" ] || continue
    swaymsg "[workspace=\"^${WS_NAME}\$\"] move container to workspace \"${TARGET_WS}\"" >/dev/null 2>&1 || true
    swaymsg "focus output $WS_OUTPUT" >/dev/null 2>&1 || true
    swaymsg "workspace \"${TARGET_WS}\"" >/dev/null 2>&1 || true
done

# focus primary output from host.conf if present and active, else first active output
PRIMARY=""
HOST_CONF="${XDG_CONFIG_HOME:-$HOME/.config}/sway/host.conf"
if [ -f "$HOST_CONF" ]; then
    PRIMARY=$(awk '/^set \$primary_output / {print $3; exit}' "$HOST_CONF")
fi

if [ -z "$PRIMARY" ] || ! printf '%s\n' "$OUTPUTS" | grep -qx "$PRIMARY"; then
    PRIMARY=$(printf '%s\n' "$OUTPUTS" | head -n 1)
fi

if [ -n "$PRIMARY" ]; then
    swaymsg "focus output $PRIMARY" >/dev/null 2>&1 || true
    swaymsg "workspace \"${PRIMARY}:1\"" >/dev/null 2>&1 || true
fi
