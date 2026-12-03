#!/usr/bin/env python3
"""Generate per-host configuration files from hosts/default.toml + host profile."""

from __future__ import annotations

import argparse
import copy
import json
import os
import socket
import sys
import tempfile
import tomllib
from pathlib import Path
from typing import Any


def deep_merge(base: dict[str, Any], override: dict[str, Any]) -> dict[str, Any]:
    """Recursively merge OVERRIDE on top of BASE without mutating inputs."""
    result = copy.deepcopy(base)
    for key, val in override.items():
        if isinstance(val, dict) and isinstance(result.get(key), dict):
            result[key] = deep_merge(result[key], val)
        else:
            result[key] = copy.deepcopy(val)
    return result


def short_hostname(name: str | None = None) -> str:
    """Return short lowercase hostname without domain suffix."""
    raw = name or socket.gethostname()
    return raw.split(".")[0].strip().lower()


def load_toml(path: Path) -> dict[str, Any]:
    """Parse a TOML file into a dictionary."""
    with path.open("rb") as fh:
        return tomllib.load(fh)


def load_host_config(
    repo_root: Path, host: str | None = None
) -> tuple[str, dict[str, Any]]:
    """Load default.toml, optional <host>.toml, and optional local.toml."""
    hosts_dir = repo_root / "hosts"
    default_path = hosts_dir / "default.toml"
    if not default_path.is_file():
        raise FileNotFoundError(f"Missing base config: {default_path}")

    target_host = short_hostname(host)
    cfg = load_toml(default_path)

    host_path = hosts_dir / f"{target_host}.toml"
    if host_path.is_file():
        cfg = deep_merge(cfg, load_toml(host_path))

    local_path = hosts_dir / "local.toml"
    if local_path.is_file():
        cfg = deep_merge(cfg, load_toml(local_path))

    return target_host, cfg


def elisp_quote(value: str) -> str:
    """Escape string for an Emacs Lisp string literal."""
    return value.replace("\\", "\\\\").replace('"', '\\"')


def sway_bool(value: bool) -> str:
    """Format Python bool as Sway on/off."""
    return "on" if value else "off"


def sway_enable(value: bool) -> str:
    """Format Python bool as Sway enabled/disabled."""
    return "enabled" if value else "disabled"


def detect_cpu_hwmon(
    hwmon_root: Path = Path("/sys/class/hwmon"), input_file: str = "temp1_input"
) -> str:
    """Find a readable CPU temperature hwmon sensor path (k10temp or coretemp)."""
    if not hwmon_root.is_dir():
        return ""
    for candidate_name in ("k10temp", "coretemp"):
        for entry in sorted(hwmon_root.iterdir()):
            name_file = entry / "name"
            sensor = entry / input_file
            if not name_file.is_file() or not sensor.is_file():
                continue
            try:
                if name_file.read_text(encoding="utf-8").strip() == candidate_name:
                    return str(sensor)
            except OSError:
                continue
    return ""


def detect_drm_outputs(drm_root: Path = Path("/sys/class/drm")) -> list[str]:
    """Return connected DRM output connector names."""
    if not drm_root.is_dir():
        return []
    outputs: list[str] = []
    for status_file in sorted(drm_root.glob("card*-*/status")):
        try:
            if status_file.read_text(encoding="utf-8").strip() != "connected":
                continue
        except OSError:
            continue
        dir_name = status_file.parent.name
        if "-" in dir_name:
            outputs.append(dir_name.split("-", 1)[1])
    return outputs


DEFAULT_PORTALS_DIR = Path("/usr/share/xdg-desktop-portal/portals")


def resolve_portal_settings(
    cfg: dict[str, Any],
    portals_dir: Path = DEFAULT_PORTALS_DIR,
) -> dict[str, Any]:
    """Resolve xdg-desktop-portal backend choices and GTK_USE_PORTAL flag."""
    portal = cfg.get("portal", {})
    default_backend = str(portal.get("default", "gtk")).strip() or "gtk"
    kde_available = (portals_dir / "kde.portal").is_file()

    raw_fc = str(portal.get("file_chooser", "auto")).strip() or "auto"
    file_chooser = (
        ("kde" if kde_available else default_backend) if raw_fc == "auto" else raw_fc
    )

    raw_ac = str(portal.get("app_chooser", "auto")).strip() or "auto"
    app_chooser = file_chooser if raw_ac == "auto" else raw_ac

    raw_gtk_portal = portal.get("gtk_use_portal", "auto")
    if isinstance(raw_gtk_portal, bool):
        gtk_use_portal = raw_gtk_portal
    else:
        gtk_use_portal = file_chooser == "kde"

    return {
        "default": default_backend,
        "file_chooser": file_chooser,
        "app_chooser": app_chooser,
        "screencast": str(portal.get("screencast", "wlr")).strip() or "wlr",
        "screenshot": str(portal.get("screenshot", "wlr")).strip() or "wlr",
        "secret": str(portal.get("secret", "gnome-keyring")).strip() or "gnome-keyring",
        "inhibit": str(portal.get("inhibit", "none")).strip() or "none",
        "gtk_use_portal": gtk_use_portal,
        "extra_raw": str(portal.get("extra_raw", "")).strip(),
    }


def render_sway_portals_conf(
    host: str,
    cfg: dict[str, Any],
    portals_dir: Path = DEFAULT_PORTALS_DIR,
) -> str:
    """Render sway/.config/xdg-desktop-portal/sway-portals.conf."""
    p = resolve_portal_settings(cfg, portals_dir=portals_dir)
    lines = [
        f"# Generated automatically by hosts/apply.py for host '{host}' - DO NOT EDIT MANUALLY",
        "[preferred]",
        f"default={p['default']}",
        f"org.freedesktop.impl.portal.FileChooser={p['file_chooser']}",
        f"org.freedesktop.impl.portal.AppChooser={p['app_chooser']}",
        f"org.freedesktop.impl.portal.ScreenCast={p['screencast']}",
        f"org.freedesktop.impl.portal.Screenshot={p['screenshot']}",
        f"org.freedesktop.impl.portal.Secret={p['secret']}",
        f"org.freedesktop.impl.portal.Inhibit={p['inhibit']}",
    ]
    if p["extra_raw"]:
        lines.append(p["extra_raw"])
    return "\n".join(lines) + "\n"


def render_environment_d_conf(
    host: str,
    cfg: dict[str, Any],
    portals_dir: Path = DEFAULT_PORTALS_DIR,
) -> str:
    """Render sway/.config/environment.d/99-host.conf for systemd user sessions."""
    apps = cfg.get("apps", {})
    portal = resolve_portal_settings(cfg, portals_dir=portals_dir)
    lines = [
        f"# Generated automatically by hosts/apply.py for host '{host}' - DO NOT EDIT MANUALLY"
    ]
    qt_theme = apps.get("qt_theme", "auto")
    if qt_theme not in ("", "auto", "none"):
        lines.append(f"QT_QPA_PLATFORMTHEME={qt_theme}")
    if portal["gtk_use_portal"]:
        lines.append("GTK_USE_PORTAL=1")
    return "\n".join(lines) + "\n"


def render_kanshi_config(host: str, cfg: dict[str, Any]) -> str:
    """Render sway/.config/kanshi/config for hosts with kanshi enabled."""
    sway = cfg.get("sway", {})
    kanshi = sway.get("kanshi", {})
    lines = [
        f"# Generated automatically by hosts/apply.py for host '{host}' - DO NOT EDIT MANUALLY"
    ]
    if not kanshi.get("enabled", False):
        lines.append("# kanshi disabled for this host")
        return "\n".join(lines) + "\n"

    internal = kanshi.get("internal_output", "eDP-1")
    mirror_script = kanshi.get(
        "mirror_script", "~/.config/sway/scripts/sh/mirror-external.sh"
    )
    out_spec = f"output {internal} enable"
    for out in sway.get("outputs", []):
        if out.get("name") == internal:
            if out.get("mode"):
                out_spec += f" mode {out['mode']}"
            if out.get("pos"):
                pos_parts = str(out["pos"]).split()
                if len(pos_parts) == 2:
                    out_spec += f" position {pos_parts[0]},{pos_parts[1]}"
            if out.get("scale") is not None:
                out_spec += f" scale {out['scale']}"
            break

    lines.extend(
        [
            "",
            "profile internal-only {",
            f"    {out_spec}",
            f"    exec {mirror_script} stop",
            "}",
            "",
            "profile mirror-external {",
            f"    {out_spec}",
            '    ...output "*" enable',
            f"    exec {mirror_script} start {internal}",
            "}",
        ]
    )
    return "\n".join(lines) + "\n"


def render_sway_host_conf(
    host: str,
    cfg: dict[str, Any],
    portals_dir: Path = DEFAULT_PORTALS_DIR,
) -> str:
    """Render sway/.config/sway/host.conf from merged host config."""
    meta = cfg.get("meta", {})
    apps = cfg.get("apps", {})
    sway = cfg.get("sway", {})
    portal = resolve_portal_settings(cfg, portals_dir=portals_dir)
    kbd = sway.get("keyboard", {})
    ptr = sway.get("pointer", {})
    tpad = sway.get("touchpad", {})
    idle = sway.get("idle", {})
    audio = sway.get("audio", {})
    binds = sway.get("binds", {})
    kanshi = sway.get("kanshi", {})
    rules = sway.get("window_rules", {}).get("rules", [])
    outputs = sway.get("outputs", [])

    explorer = apps.get("explorer", "auto")
    if explorer == "auto":
        explorer = "~/.config/sway/scripts/sh/open-explorer.sh"
    taskmanager = apps.get("taskmanager", "auto")
    if taskmanager == "auto":
        taskmanager = "~/.config/sway/scripts/sh/open-taskmanager.sh"

    launcher = apps.get("launcher", "fuzzel")
    if portal["gtk_use_portal"] and "GTK_USE_PORTAL=" not in launcher:
        launcher = f"env GTK_USE_PORTAL=1 {launcher}"

    default_editor = "env GDK_BACKEND=wayland emacsclient -c -a ''"
    lines: list[str] = [
        f"# Generated automatically by hosts/apply.py for host '{host}' - DO NOT EDIT MANUALLY",
        "# Edit hosts/default.toml or hosts/<hostname>.toml instead.",
        "",
        "### Variables",
        f"set $mod {sway.get('mod', 'Mod4')}",
        f"set $left {sway.get('left', 'h')}",
        f"set $down {sway.get('down', 'j')}",
        f"set $up {sway.get('up', 'k')}",
        f"set $right {sway.get('right', 'l')}",
        f"set $term {apps.get('terminal', 'ghostty')}",
        f"set $menu {launcher}",
        f"set $explorer {explorer}",
        f"set $taskmanager {taskmanager}",
        f"set $editor {apps.get('editor', default_editor)}",
        "set $ws ~/.config/sway/scripts/sh/workspace.sh",
    ]
    if meta.get("primary_output"):
        lines.append(f"set $primary_output {meta['primary_output']}")

    lines.extend(["", "### Startup"])
    dbus_vars = ["WAYLAND_DISPLAY", "XDG_CURRENT_DESKTOP=sway"]
    qt_theme = apps.get("qt_theme", "auto")
    if qt_theme not in ("", "auto", "none"):
        dbus_vars.append(f"QT_QPA_PLATFORMTHEME={qt_theme}")
    if portal["gtk_use_portal"]:
        dbus_vars.append("GTK_USE_PORTAL=1")
    lines.append(
        "exec dbus-update-activation-environment --systemd " + " ".join(dbus_vars)
    )

    lines.extend(
        [
            "exec swaync",
            "exec ~/.config/sway/scripts/sh/waybar.sh",
        ]
    )
    for modal in sway.get("modals", []):
        lines.append(f"exec ~/.config/sway/scripts/sh/modal.sh {modal} --hidden")

    lines.extend(
        [
            "exec command -v cliphist >/dev/null 2>&1 && exec wl-paste --watch cliphist store",
            'exec if [ -x "$HOME/.cargo/bin/wl-clip-persist" ]; then exec "$HOME/.cargo/bin/wl-clip-persist" --clipboard regular; elif command -v wl-clip-persist >/dev/null 2>&1; then exec wl-clip-persist --clipboard regular; fi',
            "exec command -v swayosd-server >/dev/null 2>&1 && exec swayosd-server",
        ]
    )

    if idle.get("enabled", True):
        dpms = int(idle.get("dpms_timeout", 600))
        idle_parts = [
            f"timeout {dpms} 'swaymsg \"output * dpms off\"' resume 'swaymsg \"output * dpms on\"'"
        ]
        lock_timeout = int(idle.get("lock_timeout", 0))
        lock_cmd = idle.get("lock_command", "").strip()
        if lock_timeout > 0 and lock_cmd:
            idle_parts.append(f"timeout {lock_timeout} '{lock_cmd}'")
        before_sleep = idle.get("before_sleep", "").strip()
        if before_sleep:
            idle_parts.append(f"before-sleep '{before_sleep}'")
        lines.append(
            "exec command -v swayidle >/dev/null 2>&1 && exec swayidle -w "
            + " ".join(idle_parts)
        )

    if idle.get("pipewire_inhibit", True):
        lines.append(
            'exec if [ -x "$HOME/.cargo/bin/wayland-pipewire-idle-inhibit" ]; then '
            'exec "$HOME/.cargo/bin/wayland-pipewire-idle-inhibit"; '
            "elif command -v wayland-pipewire-idle-inhibit >/dev/null 2>&1; then "
            "exec wayland-pipewire-idle-inhibit; fi"
        )

    lines.append("exec ~/.config/sway/scripts/sh/workspace-init.sh")
    if kanshi.get("enabled", False):
        lines.append("exec command -v kanshi >/dev/null 2>&1 && exec kanshi")

    lines.extend(["", "### Outputs & Workspaces"])
    subpixel = sway.get("subpixel", "none")
    if subpixel:
        lines.append(f"output * subpixel {subpixel}")
    bit_depth = sway.get("render_bit_depth", "").strip()
    if bit_depth:
        lines.append(f"output * render_bit_depth {bit_depth}")

    for out in outputs:
        out_name = out["name"]
        parts = [f"output {out_name}"]
        if out.get("mode"):
            parts.append(f"mode {out['mode']}")
        if out.get("pos"):
            parts.append(f"pos {out['pos']}")
        if out.get("scale") is not None:
            parts.append(f"scale {out['scale']}")
        lines.append(" ".join(parts))
        if out.get("max_render_time") is not None:
            lines.append(f"output {out_name} max_render_time {out['max_render_time']}")
        for ws_num in out.get("workspaces", []):
            lines.append(f'workspace "{out_name}:{ws_num}" output {out_name}')

    cursor_theme = apps.get("cursor_theme", "Adwaita")
    cursor_size = int(apps.get("cursor_size", 24))
    lines.extend(
        [
            "",
            "### Seat & Cursor",
            f"seat * xcursor_theme {cursor_theme} {cursor_size}",
            f'exec_always command -v gsettings >/dev/null 2>&1 && gsettings set org.gnome.desktop.interface cursor-theme "{cursor_theme}" && gsettings set org.gnome.desktop.interface cursor-size {cursor_size}',
        ]
    )
    if sway.get("sync_kde_cursor", False):
        lines.append(
            f"exec_always command -v kwriteconfig6 >/dev/null 2>&1 && "
            f"kwriteconfig6 --notify --file kcminputrc --group Mouse --key cursorTheme {cursor_theme} && "
            f"kwriteconfig6 --notify --file kcminputrc --group Mouse --key cursorSize {cursor_size}"
        )

    lines.extend(
        [
            "",
            "### Gaps, Borders & Focus",
            f"smart_gaps {sway_bool(bool(sway.get('smart_gaps', True)))}",
            f"gaps inner {int(sway.get('gaps_inner', 0))}",
            f"gaps outer {int(sway.get('gaps_outer', 0))}",
            f"hide_edge_borders {sway.get('hide_edge_borders', 'smart')}",
            f"default_border pixel {int(sway.get('border_pixel', 2))}",
            f"default_floating_border normal {int(sway.get('floating_border', 2))}",
            f"for_window [floating] border normal {int(sway.get('floating_border', 2))}",
            f"titlebar_padding {int(sway.get('titlebar_padding_h', 8))} {int(sway.get('titlebar_padding_v', 5))}",
            f"title_align {sway.get('title_align', 'center')}",
            f"focus_follows_mouse {'yes' if sway.get('focus_follows_mouse', True) else 'no'}",
            f"workspace_auto_back_and_forth {'yes' if sway.get('workspace_auto_back_and_forth', False) else 'no'}",
            'for_window [title=".*"] title_format "%title"',
            'for_window [app_id="firefox"] title_format "Mozilla Firefox"',
        ]
    )

    xkb_options = str(kbd.get("xkb_options", "")).strip()
    lines.extend(
        [
            "",
            "### Inputs",
            "input type:keyboard {",
            f'    xkb_layout "{kbd.get("xkb_layout", "pl_clean")}"',
            f"    repeat_delay {int(kbd.get('repeat_delay', 310))}",
            f"    repeat_rate {int(kbd.get('repeat_rate', 30))}",
            *([f'    xkb_options "{xkb_options}"'] if xkb_options else []),
            "}",
            "input type:pointer {",
            f"    pointer_accel {ptr.get('pointer_accel', 0.0)}",
            f"    accel_profile {ptr.get('accel_profile', 'flat')}",
            "}",
        ]
    )
    if tpad.get("enabled", True):
        lines.extend(
            [
                "input type:touchpad {",
                f"    tap {sway_enable(bool(tpad.get('tap', True)))}",
                f"    natural_scroll {sway_enable(bool(tpad.get('natural_scroll', True)))}",
                f"    dwt {sway_enable(bool(tpad.get('dwt', True)))}",
                f"    accel_profile {tpad.get('accel_profile', 'adaptive')}",
                f"    pointer_accel {tpad.get('pointer_accel', 0.0)}",
                "}",
            ]
        )

    lid_cmd = idle.get("lid_close_cmd", "").strip()
    if lid_cmd:
        lines.append(f"bindswitch --reload --locked lid:on exec {lid_cmd}")

    lines.extend(
        [
            "",
            "### Key Bindings",
            "floating_modifier $mod normal",
        ]
    )
    for key, cmd in binds.items():
        if isinstance(cmd, str) and cmd.strip():
            lines.append(f"bindsym {key} {cmd}")

    lines.extend(
        [
            "",
            'bindsym $mod+r mode "resize"',
            'mode "resize" {',
            "    bindsym $left resize shrink width 10px",
            "    bindsym $down resize grow height 10px",
            "    bindsym $up resize shrink height 10px",
            "    bindsym $right resize grow width 10px",
            '    bindsym Return mode "default"',
            '    bindsym Escape mode "default"',
            "}",
        ]
    )

    vol_step = int(audio.get("volume_step", 5))
    bright_step = int(audio.get("brightness_step", 5))
    if audio.get("bind_scroll_lock", False):
        lines.extend(
            [
                f"bindsym Scroll_Lock exec wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ {vol_step}%-",
                f"bindsym Pause exec wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ {vol_step}%+",
            ]
        )
    if audio.get("bind_xf86_audio", True):
        lines.extend(
            [
                f"bindsym --locked XF86AudioRaiseVolume exec ~/.config/sway/scripts/sh/media-osd.sh vol-up {vol_step}",
                f"bindsym --locked XF86AudioLowerVolume exec ~/.config/sway/scripts/sh/media-osd.sh vol-down {vol_step}",
                "bindsym --locked XF86AudioMute exec ~/.config/sway/scripts/sh/media-osd.sh vol-mute",
                "bindsym --locked XF86AudioMicMute exec ~/.config/sway/scripts/sh/media-osd.sh mic-mute",
            ]
        )
    if audio.get("bind_brightness", True):
        lines.extend(
            [
                f"bindsym --locked XF86MonBrightnessUp exec ~/.config/sway/scripts/sh/media-osd.sh bright-up {bright_step}",
                f"bindsym --locked XF86MonBrightnessDown exec ~/.config/sway/scripts/sh/media-osd.sh bright-down {bright_step}",
            ]
        )
    if audio.get("bind_vesktop", False):
        lines.extend(
            [
                "bindsym XF86Tools exec printf 'run-shortcut toggleMute\\n' | socat - UNIX-CONNECT:$XDG_RUNTIME_DIR/vesktop.sock",
                "bindsym XF86Launch5 exec printf 'run-shortcut toggleDeafen\\n' | socat - UNIX-CONNECT:$XDG_RUNTIME_DIR/vesktop.sock",
            ]
        )

    lines.extend(["", "### Window Rules"])
    lines.extend(rules)
    lines.extend(
        [
            'for_window [class="steam_app_.*"] {',
            "    floating enable",
            "    border none",
            "    inhibit_idle focus",
            "}",
            'no_focus [app_id="swaync-control-center"]',
            'no_focus [app_id="swaync-notification-window"]',
            'no_focus [class="steam" instance="steamwebhelper"]',
        ]
    )

    extra_raw = sway.get("extra_raw", "").strip()
    if extra_raw:
        lines.extend(["", "### Host Extra Raw", extra_raw])

    return "\n".join(lines) + "\n"


def build_workspace_icons(outputs: list[str]) -> dict[str, str]:
    """Build sway/workspaces format-icons for generic and per-output workspace names."""
    icons = {str(n): str(n) for n in range(1, 11)}
    for out in outputs:
        for n in range(1, 11):
            icons[f"{out}:{n}"] = str(n)
    icons["default"] = "?"
    return icons


def build_waybar_modules(
    cfg: dict[str, Any],
    outputs_for_icons: list[str],
    hwmon_root: Path = Path("/sys/class/hwmon"),
) -> dict[str, Any]:
    """Build Waybar module configuration dictionary."""
    wb = cfg.get("waybar", {})
    temp_abs = wb.get("temp_hwmon_path", "").strip()
    temp_input = wb.get("temp_input", "temp1_input")

    temp_cfg: dict[str, Any] = {
        "critical-threshold": int(wb.get("temp_critical", 80)),
        "interval": 2,
        "format": "{temperatureC}C",
    }
    if temp_abs:
        temp_cfg["hwmon-path-abs"] = temp_abs
        temp_cfg["input-filename"] = temp_input
    else:
        detected = detect_cpu_hwmon(hwmon_root, temp_input)
        if detected:
            temp_cfg["hwmon-path"] = detected

    return {
        "custom/recording": {
            "exec": "~/.config/sway/scripts/sh/recording-status.sh",
            "return-type": "json",
            "interval": "once",
            "signal": 8,
            "tooltip": False,
        },
        "sway/workspaces": {
            "format": "{icon}",
            "active-only": False,
            "all-outputs": False,
            "disable-scroll": True,
            "alphabetical_sort": True,
            "format-icons": build_workspace_icons(outputs_for_icons),
        },
        "cffi/clock": {
            "module_path": ".config/sway/scripts/bin/waybar-clock.so",
        },
        "custom/spotify": {
            "exec": "~/.config/sway/scripts/bin/spotify-island",
            "restart-interval": 1,
            "return-type": "json",
            "on-click": "playerctl -p spotify play-pause",
            "on-scroll-up": "playerctl -p spotify next",
            "on-scroll-down": "playerctl -p spotify previous",
            "tooltip": True,
        },
        "custom/notification": {
            "tooltip": False,
            "format": "{icon}",
            "format-icons": {
                "notification": "\uf0f3<span foreground='red'><sup>\u25cf</sup></span>",
                "none": "\uf0f3",
                "dnd-notification": "\uf1f7<span foreground='red'><sup>\u25cf</sup></span>",
                "dnd-none": "\uf1f7",
                "inhibited-notification": "\uf0f3<span foreground='red'><sup>\u25cf</sup></span>",
                "inhibited-none": "\uf0f3",
                "dnd-inhibited-notification": "\uf1f7<span foreground='red'><sup>\u25cf</sup></span>",
                "dnd-inhibited-none": "\uf1f7",
            },
            "return-type": "json",
            "exec-if": "which swaync-client",
            "exec": "swaync-client -swb",
            "on-click": "swaync-client -t -sw",
            "on-click-right": "swaync-client -d -sw",
            "escape": True,
        },
        "network": {
            "interval": 2,
            "format-wifi": "{essid}",
            "format-ethernet": "ETH",
            "format-disconnected": "OFFLINE",
            "tooltip-format": "{ipaddr}\n\u2193 {bandwidthDownBytes}  \u2191 {bandwidthUpBytes}",
            "on-click": wb.get(
                "network_on_click", "~/.config/sway/scripts/sh/modal.sh net-info"
            ),
            **(
                {"on-click-right": wb["network_on_click_right"]}
                if wb.get("network_on_click_right")
                else {}
            ),
        },
        "pulseaudio": {
            "format": "VOL {volume}%",
            "format-muted": "VOL MUTED",
            "on-click": wb.get(
                "pulseaudio_on_click",
                "~/.config/sway/scripts/sh/modal.sh audio-switcher",
            ),
            "on-click-right": wb.get(
                "pulseaudio_on_click_right",
                "~/.config/sway/scripts/sh/modal.sh pipewire-mixer",
            ),
            "on-click-middle": wb.get(
                "pulseaudio_on_click_middle",
                "pactl set-sink-mute @DEFAULT_SINK@ toggle",
            ),
            **(
                {"on-scroll-up": wb["pulseaudio_on_scroll_up"]}
                if wb.get("pulseaudio_on_scroll_up")
                else {}
            ),
            **(
                {"on-scroll-down": wb["pulseaudio_on_scroll_down"]}
                if wb.get("pulseaudio_on_scroll_down")
                else {}
            ),
        },
        "power-profiles-daemon": {
            "format": "PWR {icon}",
            "tooltip-format": "Power profile: {profile}\nDriver: {driver}",
            "tooltip": True,
            "format-icons": {
                "default": "?",
                "performance": "PERF",
                "balanced": "BAL",
                "power-saver": "SAVE",
            },
        },
        "battery": {
            "interval": 15,
            "states": {
                "warning": int(wb.get("battery_warning", 25)),
                "critical": int(wb.get("battery_critical", 10)),
            },
            "format": "BAT {capacity}%",
            "format-charging": "BAT {capacity}%+",
            "format-plugged": "BAT {capacity}%",
            "tooltip-format": "{timeTo} ({power:.1f}W)",
        },
        "tray": {
            "icon-size": 16,
            "spacing": 8,
        },
        "custom/cpu": {
            "exec": "~/.config/sway/scripts/sh/waybar-cpu.sh",
            "return-type": "json",
            "interval": 2,
            "tooltip": True,
        },
        "temperature": temp_cfg,
        "memory": {
            "interval": 2,
            "format": "RAM {used:0.1f} / {total:0.0f}G",
        },
        "clock": {
            "format": "{:%H:%M}",
            "tooltip": False,
        },
    }


def _attach_used_modules(bar: dict[str, Any], modules: dict[str, Any]) -> None:
    """Attach referenced module definitions to BAR in deterministic list order."""
    ordered_names = dict.fromkeys(
        bar["modules-left"] + bar["modules-center"] + bar["modules-right"]
    )
    for mod_name in ordered_names:
        if mod_name in modules:
            bar[mod_name] = modules[mod_name]


def render_waybar_config(
    cfg: dict[str, Any],
    hwmon_root: Path = Path("/sys/class/hwmon"),
    drm_root: Path = Path("/sys/class/drm"),
) -> str:
    """Render waybar/.config/waybar/config.host.jsonc JSON array."""
    wb = cfg.get("waybar", {})
    sway_outputs = [
        o["name"] for o in cfg.get("sway", {}).get("outputs", []) if o.get("name")
    ]
    bar_outputs = [b["output"] for b in wb.get("bars", []) if b.get("output")]
    outputs_for_icons = list(
        dict.fromkeys(sway_outputs + bar_outputs + detect_drm_outputs(drm_root))
    )

    modules = build_waybar_modules(cfg, outputs_for_icons, hwmon_root=hwmon_root)
    mode = wb.get("mode", "auto_single")
    default_height = int(wb.get("height", 28))

    bars: list[dict[str, Any]] = []
    if mode == "custom" and wb.get("bars"):
        for bar_spec in wb["bars"]:
            bar: dict[str, Any] = {
                "output": bar_spec["output"],
                "layer": "top",
                "reload_style_on_change": True,
                "position": bar_spec.get("position", wb.get("position", "top")),
                "height": int(bar_spec.get("height", default_height)),
                "exclusive": True,
                "passthrough": False,
                "spacing": 0,
                "margin-top": 0,
                "margin-left": 0,
                "margin-right": 0,
                "margin-bottom": 0,
                "modules-left": bar_spec.get("modules_left", []),
                "modules-center": bar_spec.get("modules_center", []),
                "modules-right": bar_spec.get("modules_right", []),
            }
            _attach_used_modules(bar, modules)
            bars.append(bar)
    else:
        left = wb.get("modules_left", ["sway/workspaces"])
        center = wb.get("modules_center", ["custom/spotify", "cffi/clock"])
        right = wb.get(
            "modules_right",
            [
                "custom/recording",
                "tray",
                "custom/cpu",
                "temperature",
                "memory",
                "battery",
                "network",
                "pulseaudio",
                "custom/notification",
            ],
        )
        bar = {
            "layer": "top",
            "reload_style_on_change": True,
            "position": wb.get("position", "top"),
            "height": default_height,
            "exclusive": True,
            "passthrough": False,
            "spacing": 0,
            "margin-top": 0,
            "margin-left": 0,
            "margin-right": 0,
            "margin-bottom": 0,
            "modules-left": left,
            "modules-center": center,
            "modules-right": right,
        }
        _attach_used_modules(bar, modules)
        bars.append(bar)

    return json.dumps(bars, indent=2, ensure_ascii=False) + "\n"


def render_waybar_host_css(host: str, cfg: dict[str, Any]) -> str:
    """Render waybar/.config/waybar/host.css with per-host font size."""
    wb = cfg.get("waybar", {})
    font_size = int(wb.get("font_size", 16))
    return (
        f"/* Generated automatically by hosts/apply.py for host '{host}' - DO NOT EDIT MANUALLY */\n"
        "* {\n"
        f"  font-size: {font_size}px;\n"
        "}\n"
    )


def render_fuzzel_host_ini(host: str, cfg: dict[str, Any]) -> str:
    """Render fuzzel/.config/fuzzel/host.ini with optional per-host overrides."""
    fz = cfg.get("fuzzel", {})
    lines = [
        f"# Generated automatically by hosts/apply.py for host '{host}' - DO NOT EDIT MANUALLY"
    ]
    body: list[str] = []
    font = str(fz.get("font", "")).strip()
    if font:
        body.append(f"font={font}")
    dpi_aware = str(fz.get("dpi_aware", "")).strip()
    if dpi_aware:
        body.append(f"dpi-aware={dpi_aware}")
    line_height = int(fz.get("line_height", 0) or 0)
    if line_height > 0:
        body.append(f"line-height={line_height}")
    extra = str(fz.get("extra_raw", "")).strip()
    if extra:
        body.append(extra)
    if body:
        lines.extend(["", "[main]", *body])
    return "\n".join(lines) + "\n"


def render_ghostty_host_conf(host: str, cfg: dict[str, Any]) -> str:
    """Render ghostty/.config/ghostty/host.conf."""
    g = cfg.get("ghostty", {})
    lines = [
        f"# Generated automatically by hosts/apply.py for host '{host}' - DO NOT EDIT MANUALLY",
        f"font-size = {g.get('font_size', 13)}",
        f"window-width = {int(g.get('window_width', 165))}",
        f"window-height = {int(g.get('window_height', 40))}",
        f"window-padding-x = {int(g.get('window_padding_x', 5))}",
        f"window-padding-y = {int(g.get('window_padding_y', 0))}",
        f"adjust-cell-width = {int(g.get('adjust_cell_width', -1))}",
        f"adjust-cell-height = {int(g.get('adjust_cell_height', 1))}",
        f"cursor-style = {g.get('cursor_style', 'block')}",
        f"cursor-style-blink = {'true' if g.get('cursor_style_blink', False) else 'false'}",
        f"mouse-scroll-multiplier = {g.get('mouse_scroll_mult', 4)}",
        f"copy-on-select = {g.get('copy_on_select', 'clipboard')}",
    ]
    extra = g.get("extra_raw", "").strip()
    if extra:
        lines.extend(["", extra])
    return "\n".join(lines) + "\n"


def render_zathura_host_conf(host: str, cfg: dict[str, Any]) -> str:
    """Render zathura/.config/zathura/host.conf."""
    z = cfg.get("zathura", {})
    lines = [
        f"# Generated automatically by hosts/apply.py for host '{host}' - DO NOT EDIT MANUALLY",
        f'set adjust-open "{z.get("adjust_open", "best-fit")}"',
        f"set zoom-min {int(z.get('zoom_min', 10))}",
        f"set zoom-max {int(z.get('zoom_max', 400))}",
        f"set zoom-step {int(z.get('zoom_step', 5))}",
        f"set page-v-padding {int(z.get('page_v_padding', 10))}",
        f"set page-h-padding {int(z.get('page_h_padding', 10))}",
        f"set scroll-step {int(z.get('scroll_step', 60))}",
        f"set scroll-full-overlap {z.get('scroll_overlap', 0.15)}",
        f"set page-cache-size {int(z.get('page_cache_size', 40))}",
        f"set page-thumbnail-size {int(z.get('thumbnail_size', 16777216))}",
        f"set render-loading {'true' if z.get('render_loading', False) else 'false'}",
        f'set synctex-edit-modifier "{z.get("synctex_modifier", "alt")}"',
        f"set dbus-raise-window {'true' if z.get('dbus_raise', False) else 'false'}",
    ]
    if z.get("recolor_default", False):
        lines.append("set recolor true")
    extra = z.get("extra_raw", "").strip()
    if extra:
        lines.extend(["", extra])
    return "\n".join(lines) + "\n"


def render_emacs_host_el(host: str, cfg: dict[str, Any]) -> str:
    """Render emacs/.config/emacs/host.el."""
    e = cfg.get("emacs", {})
    disabled = " ".join(f"'{m}" for m in e.get("disabled_modules", []))
    line_nums = e.get("line_numbers", "relative")
    if line_nums == "relative":
        ln_val = "'relative"
    elif line_nums == "absolute":
        ln_val = "t"
    else:
        ln_val = "nil"

    lines = [
        f";;; Generated automatically by hosts/apply.py for host '{host}' -*- lexical-binding: t; -*-",
        f'(setq my/host-font-family "{elisp_quote(e.get("font_family", "Typus Mono 92"))}"',
        f"      my/host-font-height {int(e.get('font_height', 130))}",
        f"      my/host-font-weight '{e.get('font_weight', 'light')}",
        f'      my/host-au-themes-dir "{elisp_quote(e.get("au_themes_path", "~/Dokumenty/GitHub/au-themes"))}"',
        f"      my/host-default-theme '{e.get('default_theme', 'au-salina-night')}",
        f"      my/host-fallback-theme '{e.get('fallback_theme', 'modus-vivendi')}",
        f"      my/host-line-numbers-type {ln_val}",
        f"      my/host-disabled-modules '({disabled}))",
    ]
    extra = e.get("extra_elisp", "").strip()
    if extra:
        lines.extend(["", extra])
    return "\n".join(lines) + "\n"


def render_zsh_host(
    host: str,
    cfg: dict[str, Any],
    portals_dir: Path = DEFAULT_PORTALS_DIR,
) -> str:
    """Render zsh/.zshrc.host."""
    z = cfg.get("zsh", {})
    apps = cfg.get("apps", {})
    portal = resolve_portal_settings(cfg, portals_dir=portals_dir)
    lines = [
        f"# Generated automatically by hosts/apply.py for host '{host}' - DO NOT EDIT MANUALLY"
    ]

    qt_theme = apps.get("qt_theme", "auto")
    if qt_theme not in ("", "auto", "none") and "QT_QPA_PLATFORMTHEME" not in z.get(
        "env", {}
    ):
        lines.append(f'export QT_QPA_PLATFORMTHEME="{qt_theme}"')

    if portal["gtk_use_portal"] and "GTK_USE_PORTAL" not in z.get("env", {}):
        lines.append('export GTK_USE_PORTAL="1"')

    for p in z.get("extra_paths", []):
        lines.append(f'export PATH="{p}:$PATH"')

    for k, v in z.get("env", {}).items():
        lines.append(f'export {k}="{v}"')

    for name, cmd in z.get("aliases", {}).items():
        escaped = cmd.replace("'", "'\\''")
        lines.append(f"alias {name}='{escaped}'")

    extra = z.get("extra_raw", "").strip()
    if extra:
        lines.extend(["", extra])
    return "\n".join(lines) + "\n"


def render_tiled_apps_host(host: str, cfg: dict[str, Any]) -> str:
    """Render sway/.config/sway/tiled_apps.host.list."""
    extra = cfg.get("sway", {}).get("extra_tiled_apps", [])
    lines = [f"# Generated automatically by hosts/apply.py for host '{host}'"]
    lines.extend(str(app).strip() for app in extra if str(app).strip())
    return "\n".join(lines) + "\n"


def render_wallpapers_host(host: str, cfg: dict[str, Any]) -> str:
    """Render sway/.config/sway/wallpapers.host."""
    wps = cfg.get("scripts", {}).get("wallpapers", [])
    lines = [f"# Generated automatically by hosts/apply.py for host '{host}'"]
    lines.extend(str(wp).strip() for wp in wps if str(wp).strip())
    return "\n".join(lines) + "\n"


def atomic_write_if_changed(path: Path, content: str, dry_run: bool = False) -> bool:
    """Write CONTENT to PATH atomically if changed; return True if write needed."""
    if path.is_file():
        try:
            if path.read_text(encoding="utf-8") == content:
                return False
        except OSError:
            pass
    if dry_run:
        return True
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(content)
        os.replace(tmp_name, path)
    except BaseException:
        if os.path.exists(tmp_name):
            os.unlink(tmp_name)
        raise
    return True


def sync_wireplumber_rules(
    repo_root: Path, cfg: dict[str, Any], dry_run: bool = False
) -> list[Path]:
    """Synchronize host-enabled WirePlumber rules into wireplumber.conf.d."""
    rules_src_dir = repo_root / "pipewire" / "rules"
    wp_dir = repo_root / "pipewire" / ".config" / "wireplumber" / "wireplumber.conf.d"
    enabled = [str(r) for r in cfg.get("pipewire", {}).get("enable_rules", [])]

    desired: dict[Path, str] = {}
    for rule_name in enabled:
        src = rules_src_dir / rule_name
        if not src.is_file():
            raise FileNotFoundError(f"WirePlumber rule not found: {src}")
        desired[wp_dir / f"99-host-{rule_name}"] = src.read_text(encoding="utf-8")

    changed: list[Path] = []
    if wp_dir.is_dir():
        for existing in sorted(wp_dir.glob("99-host-*.conf")):
            if existing not in desired:
                changed.append(existing)
                if not dry_run:
                    existing.unlink()

    for target, content in desired.items():
        if atomic_write_if_changed(target, content, dry_run=dry_run):
            changed.append(target)
    return changed


def apply_host(
    repo_root: Path,
    host: str | None = None,
    dry_run: bool = False,
) -> tuple[str, list[Path]]:
    """Generate all host-specific files and return (host_name, changed_paths)."""
    target_host, cfg = load_host_config(repo_root, host)

    outputs: dict[Path, str] = {
        repo_root / "sway/.config/sway/host.conf": render_sway_host_conf(
            target_host, cfg
        ),
        repo_root / "sway/.config/sway/tiled_apps.host.list": render_tiled_apps_host(
            target_host, cfg
        ),
        repo_root / "sway/.config/sway/wallpapers.host": render_wallpapers_host(
            target_host, cfg
        ),
        repo_root / "waybar/.config/waybar/config.host.jsonc": render_waybar_config(
            cfg
        ),
        repo_root / "waybar/.config/waybar/host.css": render_waybar_host_css(
            target_host, cfg
        ),
        repo_root / "fuzzel/.config/fuzzel/host.ini": render_fuzzel_host_ini(
            target_host, cfg
        ),
        repo_root / "ghostty/.config/ghostty/host.conf": render_ghostty_host_conf(
            target_host, cfg
        ),
        repo_root / "zathura/.config/zathura/host.conf": render_zathura_host_conf(
            target_host, cfg
        ),
        repo_root / "emacs/.config/emacs/host.el": render_emacs_host_el(
            target_host, cfg
        ),
        repo_root / "zsh/.zshrc.host": render_zsh_host(target_host, cfg),
        repo_root
        / "sway/.config/xdg-desktop-portal/sway-portals.conf": render_sway_portals_conf(
            target_host, cfg
        ),
        repo_root
        / "sway/.config/environment.d/99-host.conf": render_environment_d_conf(
            target_host, cfg
        ),
        repo_root / "sway/.config/kanshi/config": render_kanshi_config(
            target_host, cfg
        ),
    }

    changed: list[Path] = []
    for path, content in outputs.items():
        if atomic_write_if_changed(path, content, dry_run=dry_run):
            changed.append(path)

    # ensure optional local override file exists so Sway include never complains
    local_conf = repo_root / "sway/.config/sway/local.conf"
    if not local_conf.exists() and atomic_write_if_changed(
        local_conf,
        "# Optional machine-local Sway overrides (gitignored)\n",
        dry_run=dry_run,
    ):
        changed.append(local_conf)

    changed.extend(sync_wireplumber_rules(repo_root, cfg, dry_run=dry_run))
    return target_host, changed


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Apply host profile from hosts/*.toml")
    parser.add_argument(
        "--host", help="Override detected hostname (e.g. prometheus, dionisus)"
    )
    parser.add_argument(
        "--dry-run", action="store_true", help="Report changes without writing"
    )
    parser.add_argument(
        "--check", action="store_true", help="Exit 1 if any generated file differs"
    )
    args = parser.parse_args(argv)

    repo_root = Path(__file__).resolve().parent.parent
    host_name, changed = apply_host(
        repo_root, host=args.host, dry_run=(args.dry_run or args.check)
    )

    if args.check:
        if changed:
            print(
                f"Out of sync for host '{host_name}': {', '.join(str(p.relative_to(repo_root)) for p in changed)}"
            )
            return 1
        print(f"Host '{host_name}' configs are up to date.")
        return 0

    verb = "Would update" if args.dry_run else "Updated"
    if changed:
        print(f"[{host_name}] {verb} {len(changed)} file(s):")
        for p in changed:
            print(f"  - {p.relative_to(repo_root)}")
    else:
        print(f"[{host_name}] All generated configs already up to date.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
