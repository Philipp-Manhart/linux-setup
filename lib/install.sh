#!/usr/bin/env bash
source "$CLI_DIR/lib/modules/server.sh"
source "$CLI_DIR/lib/modules/updates.sh"
source "$CLI_DIR/lib/modules/laptop-updates.sh"
source "$CLI_DIR/lib/modules/security-audit.sh"
source "$CLI_DIR/lib/checks.sh"
source "$CLI_DIR/lib/modules/t3.sh"
source "$CLI_DIR/lib/modules/dependency-cache.sh"
source "$CLI_DIR/lib/modules/pop-packages.sh"
log() { printf '\n==> %s\n' "$*"; }
ok() { printf '✓ %s\n' "$*"; }
warn() { printf 'Warning: %s\n' "$*" >&2; }
command_exists() { command -v "$1" >/dev/null 2>&1; }

run_profile() {
  local action=$1 profile interactive=0 defaults=0 preview=0 reply reboot_flag=
  local -a modules
  shift
  profile="$(saved_profile)"
  [[ $action != plan ]] || preview=1
  while (( $# )); do
    case "$1" in
      --profile) (( $# >= 2 )) || die '--profile requires a value'; profile=$2; shift ;;
      --dry-run) preview=1 ;;
      --auto-reboot|--no-auto-reboot)
        [[ -z $reboot_flag ]] || die 'Specify only one reboot flag'
        if [[ $1 == --auto-reboot ]]; then reboot_flag=true; else reboot_flag=false; fi ;;
      --interactive) interactive=1 ;;
      --defaults) defaults=1 ;;
      --help|-h) usage; return ;;
      *) die "unknown $action option: $1" ;;
    esac
    shift
  done
  if [[ $action != install && $action != apply && $action != plan && $action != maintenance ]] && (( preview || interactive || defaults )); then
    die "Unsupported option for $action"
  fi
  if [[ -n $reboot_flag && ( $profile != server || ! $action =~ ^(plan|install|apply|maintenance)$ ) ]]; then
    die 'Reboot flags require the server profile and plan, install or apply'
  fi
  if [[ $action == maintenance ]]; then
    [[ $profile == server && $interactive == 0 ]] || die 'Use server maintenance with reboot flags or --defaults'
  fi
  resolve_profile
  if [[ $action == maintenance ]]; then
    echo "Ubuntu maintenance: security upgrades at midnight. Automatic kernel reboot: ${selected[auto_reboot]}"
    (( ! preview )) || return 0
    require_ubuntu_server
    sudo -v
    sudo apt-get install -y unattended-upgrades
    install_server_updates
    save_profile
    return
  fi
  if [[ $action == doctor || $action == diff ]]; then
    local failed=0
    if has_module server; then server_check || failed=1; else workstation_check || failed=1; fi
    if has_module t3_host; then t3_status || failed=1; fi
    return "$failed"
  fi
  show_plan
  if (( preview )); then return; fi
  (( EUID != 0 )) || die "Run as your regular sudo user"
  local ID VERSION_ID VERSION_CODENAME desktop_session=${XDG_CURRENT_DESKTOP:-}
  source /etc/os-release
  if has_module server; then
    [[ $ID == ubuntu && ( $VERSION_ID == 24.04 || $VERSION_ID == 26.04 ) ]] || die 'Requires Ubuntu Server 24.04 or 26.04 LTS'
  elif [[ $profile == pop ]]; then
    [[ $ID == pop && $VERSION_ID == 24.04 ]] || die 'Requires Pop!_OS 24.04 LTS'
    if [[ $action != update && ${desktop_session,,} != *cosmic* ]]; then
      die 'Run the pop profile from your COSMIC session'
    fi
  else
    [[ $ID == fedora ]] || die 'Requires Fedora'
    if has_module desktop && [[ ${XDG_CURRENT_DESKTOP:-} != *GNOME* || -z ${DBUS_SESSION_BUS_ADDRESS:-} ]]; then
      die 'Run the laptop profile from your GNOME session'
    fi
  fi
  if (( interactive )); then
    read -r -p 'Apply this plan? [y/N] ' reply || die 'Cancelled'
    [[ ${reply,,} == y || ${reply,,} == yes ]] || die 'Cancelled'
  fi
  if [[ $action == update ]]; then
    if has_module server; then sudo apt-get update; sudo apt-get upgrade -y; return; fi
    if [[ $profile == pop ]]; then
      sudo apt-get update
      sudo apt-get upgrade -y
    else
      sudo dnf upgrade --refresh -y
    fi
    if has_module apps || has_module pop_apps; then
      sudo flatpak update --system -y
      flatpak update --user -y
    fi
    mise upgrade
    mise reshim
    if has_module web; then npm install -g typescript@latest; fi
    if has_module data; then uv python upgrade; fi
    if has_module codex; then npm install -g @openai/codex@latest; fi
    if has_module opencode; then npm install -g opencode-ai@latest; fi
    return
  fi
  sudo -v
  save_profile
  if has_module server; then
    server_install
    if has_module t3_host; then t3_setup; fi
    return
  fi
  local work backup
  work="$(mktemp -d)"
  trap "rm -rf -- $(printf '%q' "$work")" EXIT
  mkdir -p "$state_dir/backups"
  backup="$(mktemp -d "$state_dir/backups/$(date +%Y%m%d-%H%M%S).XXXXXX")"
  log "Local pre-change copies in $backup"
  source "$CLI_DIR/lib/modules/preserve.sh"
  source "$CLI_DIR/lib/modules/environment.sh"
  local module
  for module in "${modules[@]}"; do
    case "$module" in
      t3_host) t3_setup ;;
      laptop_updates) laptop_updates_manage apply ;;
      extensions) continue ;; # Handled by the VS Code module.
      docker_group) sudo usermod -aG docker "$(id -un)" ;;
      opencode) npm install -g opencode-ai@latest ;;
      *) source "$CLI_DIR/lib/modules/$module.sh" ;;
    esac
  done
  log "Log out and back in, then run ./linux-setup doctor."
  if has_module apps || has_module pop_apps; then echo 'Join your Brave Sync chain, verify Bitwarden and run sudo tailscale up.'; fi
}
