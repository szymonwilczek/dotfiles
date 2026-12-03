#!/bin/bash
# Interactive Wi-Fi switcher using nmcli and fuzzel.
set -euo pipefail

if ! command -v nmcli >/dev/null 2>&1 || ! command -v fuzzel >/dev/null 2>&1; then
    notify-send -a "Wi-Fi" "Brak narzędzi" "Wymagane są nmcli oraz fuzzel."
    exit 1
fi

show_menu() {
    local rescan="${1:-auto}"
    local menu=""
    local active_ssid=""

    active_ssid=$(nmcli -t -f ACTIVE,SSID dev wifi 2>/dev/null | awk -F: '$1 == "yes" {print $2; exit}')
    if [ -n "$active_ssid" ]; then
        menu="[Rozłącz: $active_ssid]\n"
    fi
    menu="${menu}[Odśwież listę Wi-Fi]\n"

    local list
    list=$(nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY dev wifi list --rescan "$rescan" 2>/dev/null \
        | awk -F: '
            $2 != "" && !seen[$2]++ {
                mark = ($1 == "*") ? "* " : "  "
                sec = ($4 == "" || $4 == "--") ? "OPEN" : $4
                printf "%s%s  (%s%% · %s)\n", mark, $2, $3, sec
            }')

    printf '%b%s\n' "$menu" "$list" | fuzzel --dmenu --prompt "Wi-Fi: "
}

CHOICE=$(show_menu "auto") || exit 0
[ -n "$CHOICE" ] || exit 0

if [ "$CHOICE" = "[Odśwież listę Wi-Fi]" ]; then
    CHOICE=$(show_menu "yes") || exit 0
    [ -n "$CHOICE" ] || exit 0
fi

if [[ "$CHOICE" == \[Rozłącz:* ]]; then
    WIFI_DEV=$(nmcli -t -f DEVICE,TYPE dev status | awk -F: '$2 == "wifi" {print $1; exit}')
    if [ -n "$WIFI_DEV" ] && nmcli dev disconnect "$WIFI_DEV" >/dev/null 2>&1; then
        notify-send -a "Wi-Fi" "Rozłączono" "$WIFI_DEV"
    else
        notify-send -a "Wi-Fi" "Błąd" "Nie udało się rozłączyć Wi-Fi."
    fi
    exit 0
fi

# Extract SSID from formatted line: "[* ]<SSID>  (<signal>% · <sec>)"
SSID="${CHOICE#\* }"
SSID="${SSID#  }"
SSID="${SSID%  (*%)}"

if [ -z "$SSID" ]; then
    exit 0
fi

# Try saved connection or open network first; prompt password only when needed.
if nmcli connection show "$SSID" >/dev/null 2>&1; then
    if ERR=$(nmcli connection up "$SSID" 2>&1); then
        notify-send -a "Wi-Fi" "Połączono" "$SSID"
        exit 0
    fi
elif [[ "$CHOICE" == *"· OPEN)" ]]; then
    if ERR=$(nmcli dev wifi connect "$SSID" 2>&1); then
        notify-send -a "Wi-Fi" "Połączono" "$SSID"
        exit 0
    fi
fi

PASS=$(printf '' | fuzzel --dmenu --password --prompt "Hasło ($SSID): ") || exit 0
if [ -z "$PASS" ]; then
    exit 0
fi

if ERR=$(nmcli dev wifi connect "$SSID" password "$PASS" 2>&1); then
    notify-send -a "Wi-Fi" "Połączono" "$SSID"
else
    notify-send -a "Wi-Fi" "Błąd połączenia ($SSID)" "$ERR"
    exit 1
fi
