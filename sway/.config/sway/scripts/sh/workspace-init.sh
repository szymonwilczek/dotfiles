#!/bin/bash
# Initialize per-monitor independent workspaces
# Cleans up Sway's default plain-numbered workspaces (1, 2, 3...)
# and migrates any windows on them to proper OUTPUT:1 workspaces

sleep 0.3

OUTPUTS=$(swaymsg -t get_outputs | jq -r '.[] | select(.active) | .name')

# ensure each active output has its :1 workspace
for OUTPUT in $OUTPUTS; do
    swaymsg "focus output $OUTPUT"
    swaymsg "workspace \"${OUTPUT}:1\""
done

# clean up any plain-numbered workspaces left by sway's defaults
PLAIN_WS=$(swaymsg -t get_workspaces | jq -r '.[] | select(.name | test("^[0-9]+$")) | .name + "|" + .output')

for ENTRY in $PLAIN_WS; do
    WS_NAME="${ENTRY%%|*}"
    WS_OUTPUT="${ENTRY##*|}"
    swaymsg "[workspace=\"$WS_NAME\"]" move container to workspace "${WS_OUTPUT}:1" 2>/dev/null || true
    swaymsg "focus output $WS_OUTPUT"
    swaymsg "workspace \"${WS_OUTPUT}:1\""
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
    swaymsg "focus output $PRIMARY"
    swaymsg "workspace \"${PRIMARY}:1\""
fi
