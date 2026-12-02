#!/bin/sh
# Generic volume and brightness control via swayosd-client, with wpctl/brightnessctl fallback.
set -eu

ACTION="${1:-}"
STEP="${2:-5}"

use_osd=false
if command -v swayosd-client >/dev/null 2>&1 && pgrep -x swayosd-server >/dev/null 2>&1; then
    use_osd=true
fi

case "$ACTION" in
vol-up)
    if [ "$use_osd" = true ]; then
        exec swayosd-client --output-volume "+${STEP}"
    elif command -v wpctl >/dev/null 2>&1; then
        exec wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ "${STEP}%+"
    fi
    ;;
vol-down)
    if [ "$use_osd" = true ]; then
        exec swayosd-client --output-volume "-${STEP}"
    elif command -v wpctl >/dev/null 2>&1; then
        exec wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ "${STEP}%-"
    fi
    ;;
vol-mute)
    if [ "$use_osd" = true ]; then
        exec swayosd-client --output-volume mute-toggle
    elif command -v wpctl >/dev/null 2>&1; then
        exec wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle
    fi
    ;;
mic-mute)
    if [ "$use_osd" = true ]; then
        exec swayosd-client --input-volume mute-toggle
    elif command -v wpctl >/dev/null 2>&1; then
        exec wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle
    fi
    ;;
bright-up)
    if [ "$use_osd" = true ]; then
        exec swayosd-client --brightness "+${STEP}"
    elif command -v brightnessctl >/dev/null 2>&1; then
        exec brightnessctl set "${STEP}%+"
    fi
    ;;
bright-down)
    if [ "$use_osd" = true ]; then
        exec swayosd-client --brightness "-${STEP}"
    elif command -v brightnessctl >/dev/null 2>&1; then
        exec brightnessctl set "${STEP}%-"
    fi
    ;;
*)
    echo "Usage: $0 [vol-up|vol-down|vol-mute|mic-mute|bright-up|bright-down] [step]" >&2
    exit 1
    ;;
esac
