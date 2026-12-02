#!/bin/sh
# Launch sway-easyfocus from ~/.cargo/bin or PATH.

if [ -x "$HOME/.cargo/bin/sway-easyfocus" ]; then
    exec "$HOME/.cargo/bin/sway-easyfocus"
elif command -v sway-easyfocus >/dev/null 2>&1; then
    exec sway-easyfocus
fi

notify-send -a "Sway" "sway-easyfocus" "Binarka sway-easyfocus nie jest zainstalowana."
exit 1
