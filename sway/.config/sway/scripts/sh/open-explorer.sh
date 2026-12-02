#!/bin/sh
# Launch the desktop's configured file manager, falling back across common ones.

if command -v xdg-mime >/dev/null 2>&1 && command -v gio >/dev/null 2>&1; then
    desktop=$(xdg-mime query default inode/directory 2>/dev/null || true)
    if [ -n "$desktop" ]; then
        exec gtk-launch "$desktop" "$HOME" 2>/dev/null || true
    fi
fi

for cmd in dolphin nautilus thunar pcmanfm nemo; do
    if command -v "$cmd" >/dev/null 2>&1; then
        exec "$cmd" "$HOME"
    fi
done

for tui in yazi ranger lf; do
    if command -v "$tui" >/dev/null 2>&1; then
        exec ghostty -e "$tui" "$HOME"
    fi
done

notify-send -a "Sway" "Brak menedżera plików" "Nie znaleziono żadnego menedżera plików."
exit 1
