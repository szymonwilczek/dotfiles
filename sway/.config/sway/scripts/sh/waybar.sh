#!/bin/bash
# Starts waybar, with what it runs of sway/scripts built by make; a module
# that fails to build or load leaves the rest of the bar working
dir=~/.config/sway/scripts/src
make -s -k -C "$dir" RESTART= waybar-clock.so calendar spotify-island

# module_path of cffi/clock is relative to it
cd ~ || exit 1
HOST_CFG="${XDG_CONFIG_HOME:-$HOME/.config}/waybar/config.host.jsonc"
if [ -f "$HOST_CFG" ]; then
    LC_ALL=pl_PL.UTF-8 exec waybar -c "$HOST_CFG"
fi
LC_ALL=pl_PL.UTF-8 exec waybar
