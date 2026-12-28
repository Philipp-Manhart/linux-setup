#!/usr/bin/env bash
require_ubuntu_server() {
  local ID VERSION_ID
  source /etc/os-release
  [[ $ID == ubuntu && ( $VERSION_ID == 24.04 || $VERSION_ID == 26.04 ) ]] ||
    die 'Requires Ubuntu Server 24.04 or 26.04 LTS'
}

# Keep the existing SSH session available until a new connection succeeds.
server_install() {
  local tsip keyring=/usr/share/keyrings/tailscale-archive-keyring.gpg
  sudo apt-get update
  sudo apt-get install -y ca-certificates curl git btop ufw apparmor unattended-upgrades python3
  if ! command -v tailscale >/dev/null; then
    curl -fsSL "https://pkgs.tailscale.com/stable/ubuntu/$VERSION_CODENAME.noarmor.gpg" |
      sudo tee "$keyring" >/dev/null
    sudo chmod 644 "$keyring"
    echo "deb [signed-by=$keyring] https://pkgs.tailscale.com/stable/ubuntu $VERSION_CODENAME main" |
      sudo tee /etc/apt/sources.list.d/tailscale.list >/dev/null
    sudo apt-get update
    sudo apt-get install -y tailscale
  fi
  sudo systemctl enable --now tailscaled
  install_server_updates
  "$CLI_DIR/linux-setup" optimize
  [[ $(cat /sys/module/apparmor/parameters/enabled) == Y ]] || die 'AppArmor disabled. Resolve the kernel configuration first.'
  if ! tsip="$(tailscale ip -4 2>/dev/null)" || [[ -z $tsip ]]; then
    sudo tailscale up
    tsip="$(tailscale ip -4)"
  fi
  if [[ ! -x /usr/sbin/sshd ]]; then
    # Fresh console-only installation. Establish filtering before opening a listener.
    [[ -z ${SSH_CONNECTION:-} && -t 0 ]] || die 'Provision OpenSSH from the console.'
    [[ -s "$HOME/.ssh/authorized_keys" ]] || die "Add your public key to ~/.ssh/authorized_keys and rerun apply from the console."
    sudo grep -q '^IPV6=yes' /etc/default/ufw || die 'Enable UFW IPv6 filtering first.'
    sudo ufw default deny incoming
    sudo ufw prepend deny in proto tcp to any port 22
    sudo ufw prepend allow in on tailscale0 proto tcp to any port 22
    sudo ufw --force enable
    sudo apt-get install -y openssh-server
    sudo systemctl enable --now ssh.service
  fi
  if ! tailscale_session "$tsip"; then
    die "SSH policy unchanged. Open a key-based session with ssh $(id -un)@$tsip and rerun ./linux-setup apply there."
  fi
  sudo bash "$CLI_DIR/lib/modules/harden.sh" "$tsip" "$(id -un)"
  server_check
}

tailscale_session() {
  local peer port dest destport
  read -r peer port dest destport <<< "${SSH_CONNECTION:-}"
  [[ -n $1 && $dest == "$1" && $destport == 22 && $peer != "$dest" ]] &&
    ip route get "$peer" | grep -qw tailscale0
}

server_check() {
  local failed=0 effective address setting private_ssh=true
  for unit in tailscaled apt-daily.timer apt-daily-upgrade.timer; do
    systemctl is-active "$unit" || { echo "Inactive: $unit"; failed=1; }
  done
  if ! server_recovery_check; then private_ssh=false; failed=1; fi
  [[ $(cat /sys/module/apparmor/parameters/enabled) == Y ]] || { echo 'AppArmor disabled'; failed=1; }
  check_server_updates || failed=1
  "$CLI_DIR/linux-setup" storage check || failed=1
  if ! effective="$(sudo /usr/sbin/sshd -T)"; then
    echo 'OpenSSH effective policy could not be read.'
    failed=1
  fi
  for setting in 'permitrootlogin no' 'passwordauthentication no' 'kbdinteractiveauthentication no' 'authenticationmethods publickey' 'pubkeyauthentication yes'; do
    grep -Fxi "$setting" <<< "$effective" || { echo "Missing SSH policy: $setting"; failed=1; }
  done
  for address in 192.0.2.2 2001:db8::2; do
    if ! sudo /usr/sbin/sshd -T -C "user=$(id -un),host=example,addr=192.0.2.1,laddr=$address,lport=22" | grep -Fxi 'denyusers *'; then
      private_ssh=false
      echo "Non-Tailscale SSH login policy is missing for $address"
      failed=1
    fi
  done
  server_exposure_check "$private_ssh" || failed=1
  return "$failed"
}

server_security_audit() {
  local status=0 strict_exposure=true
  run_profile doctor --profile server || status=1
  server_patch_report || status=1
  return "$status"
}
