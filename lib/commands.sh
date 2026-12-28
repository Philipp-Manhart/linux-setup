#!/usr/bin/env bash

# Shared, read-mostly commands used by linux-setup and the installed helpers.

if [[ -z "${FEDORA_DEV_CONFIG_LOADED:-}" ]]; then
  # shellcheck source=config.sh
  source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/config.sh"
fi

fedora_dev_xdg_init() {
  export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
  export XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
  export XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
  export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
  export XDG_BIN_HOME="${XDG_BIN_HOME:-$HOME/.local/bin}"
  if [[ -z "${DEV_HOME:-}" ]]; then
    export DEV_HOME="$(fedora_dev_expand_path "$(fedora_dev_config_value paths projects '~/Code')")"
  else
    export DEV_HOME
  fi
  if [[ -z "${CODEX_SKILLS_DIR:-}" ]]; then
    export CODEX_SKILLS_DIR="$(fedora_dev_expand_path "$(fedora_dev_config_value paths codex_skills '~/.local/share/codex/skills')")"
  else
    export CODEX_SKILLS_DIR
  fi
}

fedora_dev_xdg_init

fedora_dev_have() { command -v "$1" >/dev/null 2>&1; }

fedora_dev_login_shell() {
  getent passwd "${USER:-$(id -un)}" 2>/dev/null | cut -d: -f7
}

fedora_dev_configure_ssh() {
  local ssh_dir="$HOME/.ssh" config="$HOME/.ssh/config" block_start='# BEGIN linux-setup managed GitHub defaults' block_end='# END linux-setup managed GitHub defaults'
  mkdir -p "$ssh_dir"
  chmod 700 "$ssh_dir"
  touch "$config"
  chmod 600 "$config"
  if ! grep -Fq "$block_start" "$config"; then
    {
      printf '\n%s\n' "$block_start"
      printf '%s\n' 'Host github.com' '    AddKeysToAgent yes' '    IdentityFile ~/.ssh/id_ed25519'
      printf '%s\n' "$block_end"
    } >> "$config"
  fi
  printf 'SSH config ready: %s\n' "$config"
}

fedora_dev_auth_github() {
  fedora_dev_configure_ssh
  if [[ ! -f "$HOME/.ssh/id_ed25519" ]]; then
    ssh-keygen -t ed25519 -f "$HOME/.ssh/id_ed25519" -N '' -C "${USER:-dev}@$(hostname)"
  fi
  chmod 600 "$HOME/.ssh/id_ed25519"
  chmod 644 "$HOME/.ssh/id_ed25519.pub"
  if ! fedora_dev_have gh; then printf 'GitHub CLI (gh) is not installed. Run apply first.\n' >&2; return 1; fi
  if ! gh auth status >/dev/null 2>&1; then
    gh auth login --git-protocol ssh --web
  fi
  gh ssh-key add "$HOME/.ssh/id_ed25519.pub" --title "$(hostname)-$(date +%Y-%m-%d)" 2>/dev/null || true
  gh auth setup-git
  printf 'GitHub authentication and SSH Git access are configured.\n'
}

fedora_dev_auth_codex() {
  fedora_dev_have codex || { printf 'Codex CLI is not installed. Run apply first.\n' >&2; return 1; }
  if codex login status >/dev/null 2>&1; then
    printf 'Codex is authenticated.\n'
  else
    printf 'Starting the interactive Codex login...\n'
    codex login
  fi
}

fedora_dev_skills_sync() {
  local repo branch source_dir skill target mode existing_backup synced=0
  repo="$(fedora_dev_config_value skills repository '')"
  branch="$(fedora_dev_config_value skills branch main)"
  mode="$(fedora_dev_config_value skills sync_mode symlink)"
  [[ -n "$repo" && "$repo" != *REPLACE_WITH_YOUR_GITHUB_USER* ]] || {
    printf 'Set [skills].repository in machine.toml before syncing skills.\n' >&2
    return 2
  }
  source_dir="$(fedora_dev_expand_path "$(fedora_dev_config_value skills checkout "$DEV_HOME/skills")")"
  if [[ ${1:-} == local ]]; then
    [[ -d "$source_dir" ]] || { echo "Missing skills directory: $source_dir" >&2; return 2; }
  elif [[ -e "$source_dir" ]]; then
    if ! git -C "$source_dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
      printf 'Skills checkout exists but is not a Git checkout: %s\n' "$source_dir" >&2
      printf 'Initialize it with the configured GitHub repository, then rerun: linux-setup skills sync\n' >&2
      return 2
    fi
    [[ "$(git -C "$source_dir" rev-parse --show-toplevel)" == "$(realpath "$source_dir")" ]] || return 2
    [[ "$(git -C "$source_dir" remote get-url origin)" == "$repo" && "$(git -C "$source_dir" branch --show-current)" == "$branch" ]] || {
      echo "Skills origin or branch differs from machine.toml. Preserving checkout." >&2; return 2;
    }
    if [[ -z "$(git -C "$source_dir" status --porcelain)" ]]; then
      git -C "$source_dir" pull --ff-only origin "$branch" || return 1
    else
      printf 'Skills checkout has local changes; preserving them and skipping GitHub pull.\n'
    fi
  else
    mkdir -p "$(dirname -- "$source_dir")"
    git clone --branch "$branch" "$repo" "$source_dir" || return 1
  fi
  mkdir -p "$CODEX_SKILLS_DIR"
  while IFS= read -r -d '' skill; do
    skill="$(dirname -- "$skill")"
    target="$CODEX_SKILLS_DIR/$(basename "$skill")"
    if [[ "$mode" == symlink ]]; then
      if [[ -L "$target" && "$(readlink "$target")" != "$skill" || -e "$target" && ! -L "$target" ]]; then
        existing_backup="${target}.before-linux-setup"
        if [[ -e "$existing_backup" || -L "$existing_backup" ]]; then
          printf 'Skipped skill with existing backup: %s\n' "$(basename "$skill")" >&2
          continue
        fi
        mv -- "$target" "$existing_backup" || return 1
        printf 'Preserved existing Codex skill: %s\n' "$existing_backup"
      fi
      ln -sfn "$skill" "$target" || return 1
    else
      printf 'Unsupported skills.sync_mode: %s\n' "$mode" >&2
      return 2
    fi
    printf 'Synced skill: %s\n' "$(basename "$skill")"
    synced=$((synced + 1))
  done < <(find "$source_dir" -type f -name SKILL.md -print0)
  if (( synced == 0 )); then
    printf 'No SKILL.md files found in %s\n' "$source_dir" >&2
    return 1
  fi
  printf 'Skills checkout: %s\nCodex skills:     %s\n' "$source_dir" "$CODEX_SKILLS_DIR"
}

fedora_dev_firmware() {
  fedora_dev_have fwupdmgr || { printf 'fwupdmgr is not installed.\n' >&2; return 1; }
  printf 'Refreshing firmware metadata...\n'
  sudo fwupdmgr refresh
  printf '\nAvailable firmware updates:\n'
  sudo fwupdmgr get-updates
  printf '\nNo firmware is flashed automatically.\n'
}

fedora_dev_security_check() {
  local encryption ssh_bad=0
  printf '\nSecurity baseline\n=================\n'
  if fedora_dev_have mokutil; then mokutil --sb-state 2>/dev/null | sed 's/^/Secure Boot: /'; else printf 'Secure Boot: unavailable (mokutil missing)\n'; fi
  if fedora_dev_have firewall-cmd && firewall-cmd --state >/dev/null 2>&1; then printf 'Firewall: enabled\n'; else printf 'Firewall: check failed or not running\n'; fi
  if fedora_dev_have getenforce && [[ "$(getenforce 2>/dev/null)" == Enforcing ]]; then printf 'SELinux: enforcing\n'; else printf 'SELinux: not enforcing or unavailable\n'; fi
  encryption="$(lsblk -o TYPE 2>/dev/null | grep -Fx crypt | head -n 1 || true)"
  if [[ -n "$encryption" || -s /etc/crypttab ]]; then printf 'Disk encryption: detected\n'; else printf 'Disk encryption: not detected\n'; fi
  if fedora_dev_have ssh-keygen; then
    while IFS= read -r -d '' key; do
      [[ "$(stat -c '%a' "$key" 2>/dev/null)" == 600 ]] || ssh_bad=$((ssh_bad + 1))
    done < <(find "$HOME/.ssh" -maxdepth 1 -type f -name 'id_*' ! -name '*.pub' -print0 2>/dev/null)
  fi
  if (( ssh_bad == 0 )); then printf 'SSH private-key permissions: acceptable\n'; else printf 'SSH private-key permissions: %d key(s) need chmod 600\n' "$ssh_bad"; fi
  if fedora_dev_have docker && docker info >/dev/null 2>&1; then printf 'Docker: note that docker-group users have root-equivalent daemon access\n'; else printf 'Docker: daemon unavailable\n'; fi
  printf 'DNF automatic timer: '
  systemctl is-active dnf5-automatic.timer || true
  printf 'DNF update policy (check drop-ins for overrides):\n'
  grep -hE '^[[:space:]]*(apply_updates|upgrade_type)[[:space:]]*=' /usr/share/dnf5/dnf5-plugins/automatic.conf /etc/dnf/automatic.conf /etc/dnf/automatic.conf.d/*.conf 2>/dev/null || true

}

fedora_dev_info() {
  local os desktop
  os="unknown"
  [[ -r /etc/os-release ]] && os="$(. /etc/os-release; printf '%s' "$PRETTY_NAME")"
  desktop="${XDG_CURRENT_DESKTOP:-${XDG_SESSION_DESKTOP:-unknown}}"
  printf '\nMachine inventory\n=================\n'
  printf '%-18s %s\n' 'Host' "$(hostname)" 'OS' "$os" 'Kernel' "$(uname -sr)" 'Desktop' "$desktop"
  printf '%-18s %s\n' 'CPU' "$(lscpu 2>/dev/null | awk -F: '/Model name/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')" \
    'RAM' "$(free -h 2>/dev/null | awk '/^Mem:/ {print $2}')" \
    'GPU' "$(lspci 2>/dev/null | awk -F: '/VGA compatible controller|3D controller/ {gsub(/^[ \t]+/, "", $3); print $3; exit}')" \
    'SSD' "$(lsblk -dn -o NAME,SIZE,TYPE 2>/dev/null | awk '$3 == "disk" {print $1 " " $2}' | paste -sd ', ' -)"
  printf '%-18s %s\n' 'Firmware' "$(fwupdmgr get-devices 2>/dev/null | awk -F: '/Current version/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')"
  printf '%-18s %s\n' 'Display' "$(xrandr --current 2>/dev/null | awk '/ connected/ {print $1 " " $3; exit}')"
  printf '%-18s %s\n' 'Docker' "$(docker --version 2>/dev/null || printf 'not installed')"
  printf '%-18s %s\n' 'Development' "$(mise current 2>/dev/null | tr '\n' ';' || printf 'mise unavailable')"
}

fedora_dev_update_self() {
  local repo="$FEDORA_DEV_ROOT"
  local -a git_cmd
  if [[ -d "$repo/.git" || -f "$repo/.git" ]]; then
    git_cmd=(git -C "$repo")
  elif [[ -d "$repo/.linux-setup.git" ]]; then
    git_cmd=(git --git-dir="$repo/.linux-setup.git" --work-tree="$repo")
  else
    printf 'This checkout has no Git metadata; update it from its source repository.\n' >&2
    return 1
  fi
  "${git_cmd[@]}" pull --ff-only
  printf 'Updated linux-setup from %s\n' "$repo"
}

fedora_dev_desktop_apply() {
  local desktop="$(fedora_dev_config_value machine desktop auto)" desktop_root
  desktop_root="$FEDORA_DEV_ROOT/desktop"
  [[ "$desktop" == auto ]] && desktop="${XDG_CURRENT_DESKTOP,,}"
  case "$desktop" in
    *gnome*)
      printf 'Applying common + GNOME desktop integration.\n'
      [[ -x "$desktop_root/common/apply.sh" ]] && bash "$desktop_root/common/apply.sh"
      [[ -x "$desktop_root/gnome/apply.sh" ]] && bash "$desktop_root/gnome/apply.sh"
      ;;
    *cosmic*)
      printf 'Applying common + COSMIC desktop integration.\n'
      [[ -x "$desktop_root/common/apply.sh" ]] && bash "$desktop_root/common/apply.sh"
      [[ -x "$desktop_root/cosmic/apply.sh" ]] && bash "$desktop_root/cosmic/apply.sh"
      ;;
    *)
      printf 'Applying common desktop integration only (%s).\n' "${desktop:-unknown}"
      [[ -x "$desktop_root/common/apply.sh" ]] && bash "$desktop_root/common/apply.sh"
      ;;
  esac
}

fedora_dev_desktop_wallpaper() {
  local requested="$1" image uri
  if [[ "$requested" == /* ]]; then
    image="$requested"
  else
    image="$FEDORA_DEV_ROOT/$requested"
  fi
  [[ -f "$image" ]] || {
    printf 'Wallpaper image not found: %s\n' "$image" >&2
    return 2
  }
  fedora_dev_have gsettings || {
    printf 'gsettings is required to set a GNOME wallpaper.\n' >&2
    return 1
  }
  uri="file://$(readlink -f "$image")"
  gsettings set org.gnome.desktop.background picture-uri "$uri"
  gsettings set org.gnome.desktop.background picture-uri-dark "$uri"
  printf 'GNOME wallpaper set from: %s\n' "$image"
}
