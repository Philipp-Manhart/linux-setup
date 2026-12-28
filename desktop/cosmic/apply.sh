#!/usr/bin/env bash
set -Eeuo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
state_home="${XDG_STATE_HOME:-$HOME/.local/state}"
backup="${1:-}"
cosmic="$config_home/cosmic"
wallpaper="$data_home/backgrounds/linux-setup.jpg"

set_cosmic_value() {
  local path=$1 value=$2 temporary
  if [[ -L $path ]]; then
    printf 'Refusing to overwrite symbolic link %s\n' "$path" >&2
    return 1
  fi
  if [[ -f $path && $(cat -- "$path") == "$value" ]]; then return 0; fi
  if [[ -f $path ]]; then
    if [[ -z $backup ]]; then
      mkdir -p -- "$state_home/linux-setup/backups"
      backup="$(mktemp -d "$state_home/linux-setup/backups/cosmic.XXXXXX")"
      printf 'COSMIC recovery copy: %s\n' "$backup"
    fi
    cp -p --parents -- "$path" "$backup/"
  fi
  mkdir -p -- "$(dirname -- "$path")"
  temporary="$(mktemp "$path.XXXXXX")"
  printf '%s\n' "$value" > "$temporary"
  mv -fT -- "$temporary" "$path"
}

mkdir -p -- "$(dirname -- "$wallpaper")"
if [[ -L $wallpaper ]]; then
  printf 'Refusing to overwrite symbolic link %s\n' "$wallpaper" >&2
  exit 1
fi
if ! cmp -s "$repo_root/assets/wallpapers/wallpaper.jpg" "$wallpaper"; then
  if [[ -f $wallpaper ]]; then
    if [[ -z $backup ]]; then
      mkdir -p -- "$state_home/linux-setup/backups"
      backup="$(mktemp -d "$state_home/linux-setup/backups/cosmic.XXXXXX")"
      printf 'COSMIC recovery copy: %s\n' "$backup"
    fi
    cp -p --parents -- "$wallpaper" "$backup/"
  fi
  install -m0644 "$repo_root/assets/wallpapers/wallpaper.jpg" "$wallpaper"
fi
# RON accepts JSON-style quoted strings. Escape path separators and quotes.
quoted_wallpaper=${wallpaper//\\/\\\\}
quoted_wallpaper=${quoted_wallpaper//\"/\\\"}
background="(output: \"all\", source: Path(\"$quoted_wallpaper\"), filter_by_theme: false, rotation_frequency: 900)"
for mode in com.system76.CosmicBackground{,.Dark,.Light}; do
  set_cosmic_value "$cosmic/$mode/v1/all" "$background"
  set_cosmic_value "$cosmic/$mode/v1/same-on-all" true
done
set_cosmic_value "$cosmic/com.system76.CosmicTheme.Mode/v1/is_dark" true
keyboard="$cosmic/com.system76.CosmicComp/v1/xkb_config"
if [[ ! -e $keyboard && ! -L $keyboard ]]; then
  set_cosmic_value "$keyboard" '(rules: "", model: "", layout: "de", variant: "", options: None)'
fi

mkdir -p "$config_home/dev-machine/desktop/cosmic"
printf '%s\n' 'managed-by-linux-setup' > "$config_home/dev-machine/desktop/cosmic/README"
