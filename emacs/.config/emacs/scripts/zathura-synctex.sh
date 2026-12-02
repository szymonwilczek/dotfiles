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

exec emacsclient -a '' --eval "(my/latex-synctex-jump \"$FILE_ESC\" $LINE $COL)" >/dev/null
