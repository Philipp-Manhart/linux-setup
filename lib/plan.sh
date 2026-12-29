#!/usr/bin/env bash
# Resolve once for preview, install, reconciliation and diagnostics.
state_dir="$XDG_STATE_HOME/linux-setup"
choices=(cleanup utilities extensions android docker_group codex opencode t3_host)
declare -A labels=(
  [auto_reboot]="Reboot after midnight updates when Ubuntu reports a pending kernel restart"
  [cleanup]="Remove the listed stock apps (keep Firefox if Fedora requires it)"
  [utilities]="Extra CLI utilities and LazyDocker"
  [extensions]="Extra editor tools and Atom One Dark"
  [android]="Android SDK and JDK for React Native (license prompts)"
  [docker_group]="Grant this user root-equivalent Docker group access"
  [codex]="Codex CLI, VS Code integration and personal skills"
  [t3_host]="T3 Code background service, user lingering and remote access via T3 Connect"
  [opencode]="OpenCode CLI"
)
declare -A selected=()

saved_profile() {
  if [[ -s "$state_dir/profile" ]]; then cat "$state_dir/profile"; else echo "$FEDORA_DEV_DEFAULT_PROFILE"; fi
}

resolve_profile() {
  local key value answer section=laptop
  option_file="$state_dir/options"
  profile_choices=("${choices[@]}")
  fedora_dev_profile_valid "$profile" || { echo "Unknown profile: $profile" >&2; return 2; }
  case "$profile" in
    server) modules=(server); section=server; profile_choices=(auto_reboot t3_host)
            option_file="$state_dir/server-options" ;;
    minimal) modules=(base shell); return ;;
    web) modules=(base shell web); return ;;
    data) modules=(base shell data); return ;;
    pop) modules=(base shell web data go pop_apps pop_docker vscode cosmic laptop_updates)
         profile_choices=(utilities extensions android docker_group codex opencode t3_host)
         option_file="$state_dir/pop-options" ;;
    full|laptop) modules=(base shell web data go apps docker vscode desktop laptop_updates) ;;
  esac
  for key in "${profile_choices[@]}"; do
    value="$(fedora_dev_config_value "$section" "$key" false)"
    if [[ $defaults == 0 && -f "$option_file" ]]; then
      case "$(grep -E "^$key=(true|false)$" "$option_file" || true)" in
        "$key=true") value=true ;;
        "$key=false") value=false ;;
      esac
    fi
    [[ $value == true || $value == false ]] || die "Expected boolean for $section.$key"
    if [[ $key == auto_reboot && -n $reboot_flag ]]; then
      value=$reboot_flag
    elif (( interactive )); then
      while true; do
        read -r -p "${labels[$key]} [$value] (y/n/Enter) " answer || die "Cancelled"
        case "${answer,,}" in
          '') break ;;
          y|yes) value=true; break ;;
          n|no) value=false; break ;;
        esac
      done
    fi
    selected[$key]=$value
    if [[ $key != auto_reboot && $value == true ]]; then modules+=("$key"); fi
  done
}

has_module() { [[ " ${modules[*]} " == *" $1 "* ]]; }

save_profile() {
  local key
  mkdir -p "$state_dir"
  if [[ $profile =~ ^(server|laptop|pop|full)$ && ( $interactive == 1 || $defaults == 1 || -n $reboot_flag ) ]]; then
    : > "$option_file.tmp"
    if [[ $interactive == 1 || -n $reboot_flag ]]; then
      for key in "${profile_choices[@]}"; do echo "$key=${selected[$key]}" >> "$option_file.tmp"; done
    fi
    mv "$option_file.tmp" "$option_file"
  fi
  echo "$profile" > "$state_dir/profile.tmp"
  mv "$state_dir/profile.tmp" "$state_dir/profile"
}

show_plan() {
  local item
  echo "Installation plan: $profile"
  if (( preview )); then echo 'Mode:    dry run (no changes will be made)'; fi
  for item in "${modules[@]}"; do
    case "$item" in
      server) echo 'Ubuntu Server LTS • Git, btop, AppArmor, security updates, Tailscale'
              echo "Daily security updates at 00:00 local time. Automatic kernel reboot: ${selected[auto_reboot]}"
              echo 'Preserve storage layout, bound journals, clean stale APT packages and check TRIM/SMART support.'
              echo 'Reconnect over Tailscale to enforce key-only OpenSSH and UFW.' ;;
      pop_apps) echo 'Brave Origin, Tailscale, LocalSend and Bazaar. COSMIC Store stays installed.' ;;
      pop_docker) echo 'Docker CE, Compose and Buildx via APT' ;;
      cosmic) echo 'COSMIC dark mode, wallpaper and German keyboard defaults' ;;
      base)
        if [[ $profile == pop ]]; then echo 'Pop!_OS 24.04 • Git, Git LFS, gh, btop, Fish, mise and Rust stable'
        else echo 'Fedora • Git, Git LFS, gh, btop, Fish, mise and Rust stable'; fi ;;
      shell) echo 'Starship, zoxide, JetBrains Mono Nerd Font and XDG settings' ;;
      web) echo 'Node.js, pnpm, Bun and TypeScript' ;;
      data) echo 'Python and uv' ;;
      go) echo 'Go' ;;
      apps) echo 'Brave Origin, Tailscale, LocalSend, Bazaar (replace GNOME Software), firewalld' ;;
      laptop_updates)
        if [[ $(fedora_dev_config_value laptop automatic_updates true) == true ]]; then
          echo 'Automatic OS packages and daily system and per-user Flatpak updates'
        else
          echo 'Remove linux-setup laptop update scheduling and restore distro APT policy'
        fi ;;
      docker) echo 'Docker CE, Compose and Buildx' ;;
      vscode) echo "VS Code: $(fedora_dev_config_list vscode extensions | paste -sd ' ')" ;;
      desktop) echo 'GNOME, WhiteSur-dark, wallpaper, shortcuts, Ptyxis, Blur My Shell and NextPinP' ;;
      cleanup) echo "Remove if safe: firefox firefox-langpacks $(fedora_dev_config_list laptop remove | paste -sd ' ')"
               echo "With Writer: $(fedora_dev_config_list laptop writer_dependencies | paste -sd ' ')"  ;;
      utilities)
        if [[ $profile == pop ]]; then echo 'LazyDocker + tree, bat, ripgrep, fd-find, fzf'
        else echo "LazyDocker + $(fedora_dev_config_list laptop extra_packages | paste -sd ' ')"; fi ;;
      *) echo "${labels[$item]}" ;;
    esac
  done
}

editor_extensions() {
  local name=$1
  fedora_dev_config_list vscode extensions
  if has_module codex; then echo openai.chatgpt; fi
  if has_module extensions; then
    case "$name" in
      Default) echo akamud.vscode-theme-onedark ;;
      "$VSCODE_WEB_PROFILE") fedora_dev_config_list vscode web_extensions ;;
      "$VSCODE_DATA_PROFILE") fedora_dev_config_list vscode data_extensions ;;
    esac
  fi
}
