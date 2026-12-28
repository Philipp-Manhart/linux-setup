#!/usr/bin/env bash
bash "$CLI_DIR/desktop/gnome/apply.sh"
if [[ ! -f "$XDG_DATA_HOME/icons/WhiteSur-dark/index.theme" ]]; then
  mkdir -p "$work/themes"
  git init -q "$work/icons"
  git -C "$work/icons" fetch --depth 1 https://github.com/vinceliuice/WhiteSur-icon-theme.git 73d8040da51a9ed74e47c7366e7e9ff437601a5c
  git -C "$work/icons" checkout -q --detach FETCH_HEAD
  bash "$work/icons/install.sh" -d "$work/themes"
  mkdir -p "$XDG_DATA_HOME/icons"
  for theme in "$work/themes"/WhiteSur*; do
    [[ -e "$XDG_DATA_HOME/icons/${theme##*/}" ]] || mv "$theme" "$XDG_DATA_HOME/icons/"
  done
fi
[[ -f "$XDG_DATA_HOME/icons/WhiteSur-dark/index.theme" ]] || die 'Missing WhiteSur-dark'
major="$(gnome-shell --version | grep -oE '[0-9]+' | head -1)"
for uuid in blur-my-shell@aunetx nextpinp@leonid.nasedkin; do
  if [[ ! -d "$XDG_DATA_HOME/gnome-shell/extensions/$uuid" ]]; then
    url="$(curl -fsSLG https://extensions.gnome.org/extension-info/ --data-urlencode "uuid=$uuid" --data-urlencode "shell_version=$major" |
      jq -er --arg uuid "$uuid" 'select(.uuid==$uuid) | .download_url | select(startswith("/download-extension/"))')"
    curl -fsSL "https://extensions.gnome.org$url" -o "$work/$uuid.zip"
    gnome-extensions install "$work/$uuid.zip"
  fi
done
dconf load /org/gnome/ < "$CLI_DIR/desktop/gnome/preferences.ini"
# Preserve unrelated shortcuts and extensions, including entries unknown to
# the running Shell until the first logout.
/usr/bin/python3 - <<'PY'
from gi.repository import Gio
shell = Gio.Settings.new("org.gnome.shell")
wanted = ["blur-my-shell@aunetx", "nextpinp@leonid.nasedkin"]
shell.set_strv("enabled-extensions", list(dict.fromkeys(shell.get_strv("enabled-extensions") + wanted)))
shell.set_strv("disabled-extensions", [x for x in shell.get_strv("disabled-extensions") if x not in wanted])
keys = Gio.Settings.new("org.gnome.settings-daemon.plugins.media-keys")
paths = keys.get_strv("custom-keybindings")
terminal = "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/linux-setup-terminal/"
def shortcut(path):
    return Gio.Settings.new_with_path("org.gnome.settings-daemon.plugins.media-keys.custom-keybinding", path)
if not any(shortcut(p).get_string("binding").lower() == "<super>t" for p in paths):
    entry = shortcut(terminal)
    for key, value in (("binding","<Super>t"),("command","ptyxis"),("name","Terminal")):
        entry.set_string(key, value)
    keys.set_strv("custom-keybindings", list(dict.fromkeys(paths+[terminal])))
Gio.Settings.sync()
PY
mkdir -p "$XDG_DATA_HOME/backgrounds"
wallpaper="$XDG_DATA_HOME/backgrounds/linux-setup.jpg"
preserve_file "$wallpaper"
cp "$CLI_DIR/assets/wallpapers/wallpaper.jpg" "$wallpaper"
fedora_dev_desktop_wallpaper "$wallpaper"
