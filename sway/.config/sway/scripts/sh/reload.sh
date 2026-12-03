#!/bin/sh
# Regenerate host config and tiled rules, reload Sway, and restart Waybar.
set -eu

SWAY_CONF=$(realpath "${XDG_CONFIG_HOME:-$HOME/.config}/sway/config")
REPO_ROOT=$(dirname "$(dirname "$(dirname "$(dirname "$SWAY_CONF")")")")

if [ -x "$REPO_ROOT/hosts/apply.py" ]; then
    "$REPO_ROOT/hosts/apply.py"
fi

"$HOME/.config/sway/scripts/sh/generate-tiled-rules.sh"
systemctl --user try-restart xdg-desktop-portal.service >/dev/null 2>&1 || true
pkill -HUP -x kanshi >/dev/null 2>&1 || true
swaymsg reload
pkill -x waybar 2>/dev/null || true
exec "$HOME/.config/sway/scripts/sh/waybar.sh"
