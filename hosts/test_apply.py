"""Unit tests for hosts/apply.py."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import apply as hosts_apply


class HostConfigTests(unittest.TestCase):
    """Verify host merging, Sway/Waybar/Emacs/Zsh generation, and edge cases."""

    def setUp(self) -> None:
        self.repo_root = Path(__file__).resolve().parent.parent
        self.tmp = Path(tempfile.mkdtemp(prefix="hosts-test-"))
        shutil.copytree(self.repo_root / "hosts", self.tmp / "hosts")
        (self.tmp / "pipewire" / "rules").mkdir(parents=True)
        (self.tmp / "pipewire" / "rules" / "51-headphones-dt770.conf").write_text(
            "# dt770\n", encoding="utf-8"
        )
        (self.tmp / "pipewire" / "rules" / "52-monitor-hdmi.conf").write_text(
            "# hdmi\n", encoding="utf-8"
        )

    def tearDown(self) -> None:
        shutil.rmtree(self.tmp, ignore_errors=True)

    def test_deep_merge_preserves_defaults_and_overrides_leaves(self) -> None:
        base = {"a": {"x": 1, "y": 2}, "lst": [1, 2]}
        over = {"a": {"y": 99}, "lst": [3]}
        merged = hosts_apply.deep_merge(base, over)
        self.assertEqual(merged, {"a": {"x": 1, "y": 99}, "lst": [3]})
        self.assertEqual(base["a"]["y"], 2)

    def test_unknown_host_falls_back_cleanly_to_default(self) -> None:
        host, changed = hosts_apply.apply_host(self.tmp, host="unknown-box.example.com")
        self.assertEqual(host, "unknown-box")
        self.assertTrue(changed)
        sway_conf = (self.tmp / "sway/.config/sway/host.conf").read_text(
            encoding="utf-8"
        )
        self.assertIn("input type:touchpad", sway_conf)
        self.assertIn("open-explorer.sh", sway_conf)
        self.assertIn("open-taskmanager.sh", sway_conf)
        self.assertNotIn("kwriteconfig6", sway_conf)
        self.assertNotIn("Scroll_Lock", sway_conf)

    def test_prometheus_profile_matches_desktop_outputs_and_bars(self) -> None:
        hosts_apply.apply_host(self.tmp, host="prometheus")
        sway_conf = (self.tmp / "sway/.config/sway/host.conf").read_text(
            encoding="utf-8"
        )
        self.assertIn("output DP-2 mode 1920x1080@179.821Hz pos 1920 0", sway_conf)
        self.assertIn("output DP-2 max_render_time 2", sway_conf)
        self.assertIn('workspace "HDMI-A-1:1" output HDMI-A-1', sway_conf)
        self.assertIn("kwriteconfig6", sway_conf)
        self.assertIn("bindsym Scroll_Lock", sway_conf)
        self.assertNotIn("xkb_options", sway_conf)
        self.assertNotIn("exec command -v kanshi", sway_conf)

        wb = json.loads(
            (self.tmp / "waybar/.config/waybar/config.host.jsonc").read_text(
                encoding="utf-8"
            )
        )
        self.assertEqual([b["output"] for b in wb], ["DP-2", "DP-1", "HDMI-A-1"])
        self.assertEqual(wb[2]["position"], "bottom")
        self.assertEqual(
            wb[0]["temperature"]["hwmon-path-abs"],
            "/sys/devices/pci0000:00/0000:00:18.3/hwmon",
        )
        self.assertNotIn("power-profiles-daemon", wb[0])
        self.assertNotIn("on-click-right", wb[0]["network"])
        self.assertNotIn("on-scroll-up", wb[0]["pulseaudio"])
        self.assertIn("audio-switcher", wb[0]["pulseaudio"]["on-click"])

        wp_dir = self.tmp / "pipewire/.config/wireplumber/wireplumber.conf.d"
        self.assertTrue((wp_dir / "99-host-51-headphones-dt770.conf").is_file())
        self.assertTrue((wp_dir / "99-host-52-monitor-hdmi.conf").is_file())

        portals = (
            self.tmp / "sway/.config/xdg-desktop-portal/sway-portals.conf"
        ).read_text(encoding="utf-8")
        self.assertIn("org.freedesktop.impl.portal.FileChooser=kde", portals)
        self.assertIn("org.freedesktop.impl.portal.AppChooser=kde", portals)
        env_d = (self.tmp / "sway/.config/environment.d/99-host.conf").read_text(
            encoding="utf-8"
        )
        self.assertIn("QT_QPA_PLATFORMTHEME=kde", env_d)
        self.assertIn("GTK_USE_PORTAL=1", env_d)
        self.assertIn("set $menu env GTK_USE_PORTAL=1 fuzzel", sway_conf)
        self.assertIn("GTK_USE_PORTAL=1", sway_conf)
        zshrc_host = (self.tmp / "zsh/.zshrc.host").read_text(encoding="utf-8")
        self.assertIn('export GTK_USE_PORTAL="1"', zshrc_host)
        waybar_css = (self.tmp / "waybar/.config/waybar/host.css").read_text(encoding="utf-8")
        self.assertIn("font-size: 16px;", waybar_css)
        fuzzel_ini = (self.tmp / "fuzzel/.config/fuzzel/host.ini").read_text(encoding="utf-8")
        self.assertNotIn("[main]", fuzzel_ini)

    def test_dionisus_profile_and_wireplumber_cleanup(self) -> None:
        hosts_apply.apply_host(self.tmp, host="prometheus")
        hosts_apply.apply_host(self.tmp, host="dionisus")

        sway_conf = (self.tmp / "sway/.config/sway/host.conf").read_text(
            encoding="utf-8"
        )
        self.assertIn("output eDP-1 mode 1920x1080 pos 0 0 scale 1.0", sway_conf)
        self.assertIn(
            "bindswitch --reload --locked lid:on exec systemctl suspend", sway_conf
        )
        self.assertIn("XF86MonBrightnessUp", sway_conf)
        self.assertNotIn("kwriteconfig6", sway_conf)
        self.assertNotIn("Scroll_Lock", sway_conf)
        self.assertIn('xkb_options "ctrl:nocaps"', sway_conf)
        self.assertIn('workspace "eDP-1:1" output eDP-1', sway_conf)
        self.assertIn('workspace "eDP-1:10" output eDP-1', sway_conf)
        self.assertIn("exec command -v kanshi", sway_conf)
        self.assertIn(
            "bindsym $mod+Shift+n exec env XDG_CURRENT_DESKTOP=GNOME gnome-control-center wifi",
            sway_conf,
        )
        self.assertIn(
            'for_window [app_id="org.gnome.Settings"] floating enable', sway_conf
        )
        self.assertIn(
            "bindsym $mod+Shift+m exec ~/.config/sway/scripts/sh/mirror-external.sh toggle eDP-1",
            sway_conf,
        )
        self.assertIn(
            "bindsym --locked $mod+F1 exec ~/.config/sway/scripts/sh/media-osd.sh vol-mute",
            sway_conf,
        )
        self.assertIn(
            "bindsym --locked $mod+F4 exec ~/.config/sway/scripts/sh/media-osd.sh bright-down 5",
            sway_conf,
        )
        self.assertIn(
            "bindsym --locked $mod+F5 exec ~/.config/sway/scripts/sh/media-osd.sh bright-up 5",
            sway_conf,
        )

        kanshi_conf = (self.tmp / "sway/.config/kanshi/config").read_text(
            encoding="utf-8"
        )
        self.assertIn("profile internal-only", kanshi_conf)
        self.assertIn("profile mirror-external", kanshi_conf)
        self.assertIn('...output "*" enable', kanshi_conf)
        self.assertIn("mirror-external.sh start eDP-1", kanshi_conf)
        self.assertIn("mirror-external.sh stop", kanshi_conf)

        wb = json.loads(
            (self.tmp / "waybar/.config/waybar/config.host.jsonc").read_text(
                encoding="utf-8"
            )
        )
        self.assertEqual(len(wb), 1)
        self.assertNotIn("output", wb[0])
        self.assertEqual(wb[0]["height"], 32)
        self.assertIn("battery", wb[0])
        self.assertIn("power-profiles-daemon", wb[0])
        self.assertEqual(wb[0]["sway/workspaces"]["format-icons"]["eDP-1:1"], "1")
        self.assertTrue(
            wb[0]["network"]["on-click-right"].endswith("gnome-control-center wifi")
        )
        self.assertTrue(
            wb[0]["pulseaudio"]["on-click"].endswith("media-osd.sh vol-mute")
        )
        self.assertTrue(
            wb[0]["pulseaudio"]["on-scroll-up"].endswith("media-osd.sh vol-up 5")
        )
        self.assertTrue(
            wb[0]["pulseaudio"]["on-scroll-down"].endswith("media-osd.sh vol-down 5")
        )

        waybar_css = (self.tmp / "waybar/.config/waybar/host.css").read_text(encoding="utf-8")
        self.assertIn("font-size: 19px;", waybar_css)
        ghostty_conf = (self.tmp / "ghostty/.config/ghostty/host.conf").read_text(encoding="utf-8")
        self.assertIn("font-size = 14", ghostty_conf)
        emacs_el = (self.tmp / "emacs/.config/emacs/host.el").read_text(encoding="utf-8")
        self.assertIn("my/host-font-height 145", emacs_el)
        fuzzel_ini = (self.tmp / "fuzzel/.config/fuzzel/host.ini").read_text(encoding="utf-8")
        self.assertIn("dpi-aware=no", fuzzel_ini)
        self.assertIn("Typus Mono 95:size=11", fuzzel_ini)

        # Switching from prometheus to dionisus must remove desktop WirePlumber rules.
        wp_dir = self.tmp / "pipewire/.config/wireplumber/wireplumber.conf.d"
        self.assertEqual(list(wp_dir.glob("99-host-*.conf")), [])

        portals = (
            self.tmp / "sway/.config/xdg-desktop-portal/sway-portals.conf"
        ).read_text(encoding="utf-8")
        self.assertIn("org.freedesktop.impl.portal.FileChooser=gtk", portals)
        env_d = (self.tmp / "sway/.config/environment.d/99-host.conf").read_text(
            encoding="utf-8"
        )
        self.assertNotIn("GTK_USE_PORTAL=1", env_d)
        self.assertIn("set $menu fuzzel", sway_conf)

    def test_bind_override_and_disable_plus_local_toml(self) -> None:
        (self.tmp / "hosts/local.toml").write_text(
            '[sway.binds]\n"$mod+q" = ""\n"$mod+g" = "exec echo custom"\n',
            encoding="utf-8",
        )
        hosts_apply.apply_host(self.tmp, host="dionisus")
        sway_conf = (self.tmp / "sway/.config/sway/host.conf").read_text(
            encoding="utf-8"
        )
        self.assertNotIn("bindsym $mod+q ", sway_conf)
        self.assertIn("bindsym $mod+g exec echo custom", sway_conf)

    def test_idempotency_and_hwmon_autodetect(self) -> None:
        hwmon = self.tmp / "hwmon"
        (hwmon / "hwmon5").mkdir(parents=True)
        (hwmon / "hwmon5/name").write_text("coretemp\n", encoding="utf-8")
        (hwmon / "hwmon5/temp1_input").write_text("45000\n", encoding="utf-8")
        drm = self.tmp / "drm"
        (drm / "card1-eDP-1").mkdir(parents=True)
        (drm / "card1-eDP-1/status").write_text("connected\n", encoding="utf-8")

        _, cfg = hosts_apply.load_host_config(self.tmp, "dionisus")
        wb = json.loads(
            hosts_apply.render_waybar_config(cfg, hwmon_root=hwmon, drm_root=drm)
        )
        self.assertEqual(
            wb[0]["temperature"]["hwmon-path"], str(hwmon / "hwmon5/temp1_input")
        )

        _, first = hosts_apply.apply_host(self.tmp, host="dionisus")
        self.assertTrue(first)
        _, second = hosts_apply.apply_host(self.tmp, host="dionisus")
        self.assertEqual(second, [])

    def test_waybar_output_deterministic_across_hash_seeds(self) -> None:
        script = (
            f"import sys; sys.path.insert(0, {str(self.tmp / 'hosts')!r}); "
            f"import apply; from pathlib import Path; "
            f"_, cfg = apply.load_host_config(Path({str(self.tmp)!r}), 'prometheus'); "
            f"sys.stdout.write(apply.render_waybar_config(cfg))"
        )
        renders = []
        for seed in ("1", "42", "999"):
            env = {**os.environ, "PYTHONHASHSEED": seed}
            res = subprocess.run(
                [sys.executable, "-c", script],
                check=True,
                capture_output=True,
                text=True,
                env=env,
            )
            renders.append(res.stdout)
        self.assertEqual(renders[0], renders[1])
        self.assertEqual(renders[1], renders[2])

    def test_portal_auto_detection(self) -> None:
        _, cfg = hosts_apply.load_host_config(self.tmp, "unknown-box")
        portals_with_kde = self.tmp / "portals-kde"
        portals_with_kde.mkdir()
        (portals_with_kde / "kde.portal").write_text("[portal]\n", encoding="utf-8")
        resolved_kde = hosts_apply.resolve_portal_settings(
            cfg, portals_dir=portals_with_kde
        )
        self.assertEqual(resolved_kde["file_chooser"], "kde")
        self.assertEqual(resolved_kde["app_chooser"], "kde")
        self.assertTrue(resolved_kde["gtk_use_portal"])

        portals_no_kde = self.tmp / "portals-gtk"
        portals_no_kde.mkdir()
        resolved_gtk = hosts_apply.resolve_portal_settings(
            cfg, portals_dir=portals_no_kde
        )
        self.assertEqual(resolved_gtk["file_chooser"], "gtk")
        self.assertEqual(resolved_gtk["app_chooser"], "gtk")
        self.assertFalse(resolved_gtk["gtk_use_portal"])


if __name__ == "__main__":
    unittest.main()
