#!/bin/sh
# Launch an available GUI or terminal system monitor.

for cmd in plasma-systemmonitor gnome-system-monitor xfce4-taskmanager; do
    if command -v "$cmd" >/dev/null 2>&1; then
        exec "$cmd"
    fi
done

for tui in btop htop top; do
    if command -v "$tui" >/dev/null 2>&1; then
        exec ghostty --title=floating_top -e "$tui"
    fi
done

exit 1
