#!/usr/bin/env bash
# Keep only settings touched here. Never copy browser data, keys or tokens.
preserve_file() {
  local path=$1
  [[ ! -L "$path" ]] || die "Refusing to overwrite symbolic link $path"
  if [[ -f "$path" ]]; then cp -p --parents -- "$path" "$backup/"; fi
}
for path in "$XDG_CONFIG_HOME"/{environment.d/10-dev-machine.conf,fish/conf.d/{10-dev-machine,20-linux-setup}.fish,fish/functions/{mkcd,code-web,code-data}.fish,git/config,git/ignore,starship.toml,mise/config.toml,uv/.python-version} "$HOME/.gitconfig"; do
  preserve_file "$path"
done
if has_module apps || has_module pop_apps; then
  for path in "$XDG_CONFIG_HOME"/{mimeapps.list,gtk-3.0/bookmarks,Code/User/{,profiles/*/}{settings,keybindings}.json} "$XDG_DATA_HOME/applications/mimeapps.list"; do
    preserve_file "$path"
  done
fi
if has_module apps; then
  for schema in desktop/interface desktop/peripherals/touchpad desktop/wm desktop/input-sources desktop/background shell/extensions/blur-my-shell shell/extensions/auto-pip-manager shell/keybindings settings-daemon/plugins/media-keys settings-daemon/plugins/power mutter nautilus/preferences Ptyxis; do
    dconf dump "/org/gnome/$schema/" > "$backup/${schema//\//-}.dconf"
  done
  for key in enabled-extensions disabled-extensions favorite-apps; do
    gsettings get org.gnome.shell "$key" > "$backup/$key"
  done
fi
