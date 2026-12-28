#!/usr/bin/env bash

server_recovery_check() {
  printf '\nTailscale recovery check\n'
  /usr/bin/python3 -I "$CLI_DIR/lib/modules/server-network.py" recovery
}

server_exposure_check() {
  local failed=0 firewall
  local -a network_args=(exposure --config "$FEDORA_DEV_CONFIG_FILE")
  if [[ $1 == true ]]; then network_args+=(--private-ssh); fi
  if [[ ${strict_exposure:-false} == true ]]; then network_args+=(--strict); fi
  printf '\nListening TCP and UDP sockets (local bindings)\n'
  sudo ss -lntup || failed=1

  printf '\nUFW rules\n'
  firewall="$(sudo env LC_ALL=C ufw status verbose)" || return 1
  printf '%s\n' "$firewall"
  grep -q '^Status: active' <<< "$firewall" || failed=1
  grep -q 'Default: deny (incoming)' <<< "$firewall" || failed=1
  grep -Eq '^22/tcp on tailscale0 +ALLOW IN' <<< "$firewall" || failed=1
  grep -Eq '^22/tcp +DENY IN' <<< "$firewall" || failed=1
  grep -Eq '^22/tcp [(]v6[)] +DENY IN' <<< "$firewall" || {
    echo 'No explicit IPv6 SSH deny rule found.'
    failed=1
  }
  sudo grep -q '^IPV6=yes$' /etc/default/ufw || {
    echo 'UFW IPv6 filtering is disabled or could not be verified.'
    failed=1
  }

  printf '\nAppArmor policy\n'
  sudo aa-status || failed=1

  printf '\nRootful Docker service\n'
  if systemctl is-active --quiet docker.service; then
    sudo docker --host unix:///var/run/docker.sock ps --format 'table {{.Names}}\t{{.Ports}}' || failed=1
    network_args+=(--docker)
    echo 'Review published ports. Docker can forward traffic independently of UFW.'
  else
    echo 'No active system Docker service detected.'
  fi
  printf '\nHost exposure review\n'
  /usr/bin/python3 -I "$CLI_DIR/lib/modules/server-network.py" "${network_args[@]}" || failed=1
  return "$failed"
}

server_patch_report() {
  local failed=0
  printf '\nSecurity update health\n'
  /usr/bin/python3 -I "$CLI_DIR/lib/modules/patch-health.py" report || failed=1

  printf '\nConfigured unattended-upgrade origin rules (APT values)\n'
  apt-config dump | awk '/^Unattended-Upgrade::(Allowed-Origins|Origins-Pattern):: / { print; found=1 } END { exit !found }' || {
    echo 'No configured unattended-upgrade origin rules found.'
    failed=1
  }

  printf '\nCached Ubuntu security origins\n'
  apt-cache policy | awk '/release / && /o=Ubuntu([,]|ESM)/ && /-security/ { print; found=1 } END { exit !found }' || {
    echo 'No Ubuntu security origin found in the current package cache.'
    failed=1
  }

  printf '\nRecent APT timer service logs\n'
  sudo journalctl -u apt-daily.service -u apt-daily-upgrade.service --no-pager -n 12 || failed=1
  printf '\nRecent unattended-upgrade log\n'
  sudo tail -n 12 /var/log/unattended-upgrades/unattended-upgrades.log ||
    echo 'No readable unattended-upgrade log yet.'
  return "$failed"
}

server_heartbeat() {
  local action=$1 url name path
  local ID VERSION_ID
  source /etc/os-release
  [[ $ID == ubuntu && ( $VERSION_ID == 24.04 || $VERSION_ID == 26.04 ) ]] ||
    die 'Patch heartbeat requires Ubuntu Server 24.04 or 26.04 LTS.'
  case "$action" in
    enable)
      [[ -t 0 ]] || die 'Run heartbeat enable from a terminal.'
      sudo -v
      read -rsp 'Healthchecks.io UUID ping URL: ' url
      printf '\n'
      [[ $url =~ ^https://hc-ping\.com/[[:xdigit:]]{8}-([[:xdigit:]]{4}-){3}[[:xdigit:]]{12}$ ]] ||
        die 'Expected a Healthchecks.io UUID ping URL.'
      for path in /usr/local/lib/linux-setup/patch-health.py \
        /etc/systemd/system/linux-setup-patch-health.{service,timer}; do
        if sudo test -e "$path" && ! sudo grep -Fxq '# managed by linux-setup' "$path"; then
          die "Refusing to overwrite an unmanaged file at $path"
        fi
      done
      sudo install -Dm0644 "$CLI_DIR/lib/modules/patch-health.py" /usr/local/lib/linux-setup/patch-health.py
      for name in linux-setup-patch-health.{service,timer}; do
        sudo install -Dm0644 "$CLI_DIR/config/$name" "/etc/systemd/system/$name"
      done
      printf '%s\n' "$url" | sudo install -Dm0600 /dev/stdin /etc/linux-setup/patch-health-url
      sudo systemctl daemon-reload
      sudo systemctl enable --now linux-setup-patch-health.timer
      ;;
    disable)
      sudo systemctl disable --now linux-setup-patch-health.timer
      sudo systemctl stop linux-setup-patch-health.service
      ;;
    *) die 'Usage: linux-setup security heartbeat {enable|disable}' ;;
  esac
}
