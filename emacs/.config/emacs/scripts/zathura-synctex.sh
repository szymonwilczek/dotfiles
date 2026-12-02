#!/bin/bash
# Inverse SyncTeX handler invoked by Zathura to jump into Emacs.
set -euo pipefail

FILE="${1:-}"
LINE="${2:-1}"
COL="${3:-0}"

[ -n "$FILE" ] || exit 1

case "$LINE" in
'' | *[!0-9-]*) LINE=1 ;;
esac
[ "$LINE" -lt 1 ] 2>/dev/null && LINE=1

case "$COL" in
'' | *[!0-9-]*) COL=0 ;;
esac

FILE_ESC=${FILE//\\/\\\\}
FILE_ESC=${FILE_ESC//\"/\\\"}
FILE_ESC=${FILE_ESC//$'\n'/}

FRAME_TITLE=$(emacsclient -a '' --eval "(my/latex-synctex-jump \"$FILE_ESC\" $LINE $COL)" 2>/dev/null) || exit 1

FRAME_TITLE=${FRAME_TITLE#\"}
FRAME_TITLE=${FRAME_TITLE%\"}

if command -v swaymsg >/dev/null 2>&1 && [ -n "${SWAYSOCK:-}" ] && command -v jq >/dev/null 2>&1; then
    CON_ID=""
    if [ -n "$FRAME_TITLE" ]; then
        CON_ID=$(swaymsg -t get_tree 2>/dev/null | jq -r --arg t "$FRAME_TITLE" '
            [.. | objects
             | select(.app_id? == "emacs"
                      and .name? == $t
                      and .name? != "jot-scratch"
                      and ((.marks // []) | index("jot_scratch") | not))
             | .id] | first // empty
        ') || CON_ID=""
    fi
    if [ -z "$CON_ID" ]; then
        CON_ID=$(swaymsg -t get_tree 2>/dev/null | jq -r '
            [.. | objects
             | select(.app_id? == "emacs"
                      and .name? != "jot-scratch"
                      and ((.marks // []) | index("jot_scratch") | not))
             | .id] | first // empty
        ') || CON_ID=""
    fi
    [ -n "$CON_ID" ] && swaymsg -q "[con_id=$CON_ID] focus" >/dev/null 2>&1 || true
fi
