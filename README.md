<div align="center">

<img src="assets/readme.png" alt="Dotfiles Banner"/>

<br/>

_My very personal configuration of my very personal dotfiles_

> Yeah, that image is a screenshot of my Neovim dashboard.

</div>

## Managed with GNU Stow

These dotfiles are managed using **GNU Stow**, which creates symbolic links from your home directory pointing to the repository:

```sh
git clone <repo-url> ~/Documents/GitHub/dotfiles
cd ~/Dokumenty/Documents/dotfiles
stow -t ~ emacs ghostty git nvim pipewire starship sway tmux vim waybar zathura zsh
```

### Host Profiles (`hosts/`)

Machine-specific and shared Sway, Waybar, Ghostty, Zathura, Emacs, Zsh, and WirePlumber settings are configured via TOML under `hosts/`:

- `hosts/default.toml` - shared baseline parameters across all hosts
- `hosts/<hostname>.toml` - host overrides (`hosts/prometheus.toml`, `hosts/dionisus.toml`)
- `hosts/local.toml` - optional untracked local overrides (gitignored)

Generate the active host's configs and build the Sway C helpers:

```sh
./hosts/apply.py
./sway/.config/sway/scripts/sh/generate-tiled-rules.sh
make -C sway/.config/sway/scripts/src all
```

## 📸 Screenshots

Since I'm using `sway` most of the time I don't even see my wallpaper. Very often I see just my terminal (shoutout [`ghostty`](https://ghostty.org/)!)

I've used multiple configurations, some of them ~are~ [were](https://github.com/szymonwilczek/dotfiles/blob/373c046154e8dd032a163467e3dd7f5c8be27ca8/README.md) listed down below. \
Current one is at the very top of the very bottom of that README:

#### Sway (Current)

<img alt="sway" src="assets/sway-prometheus.png" />
