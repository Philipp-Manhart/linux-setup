#!/usr/bin/env bash
# Keep the desktop's launcher when present. New hosts use the official stable CLI.
t3_cli() {
  local bin
  for bin in "${T3CODE_HOME:-$HOME/.t3}/bin/t3" "${T3CODE_INSTALL_BIN_DIR:-$HOME/.local/bin}/t3"; do
    if [[ -x $bin ]]; then echo "$bin"; return; fi
  done
  command -v t3
}

t3_setup() {
  local cli state user
  (( EUID != 0 )) || die 'Run T3 setup as your regular user'
  user=$(id -un)
  if ! cli=$(t3_cli); then
    log 'Installing the stable T3 Code CLI for this user'
    # Finish the download before running the installer.
    local installer
    installer=$(curl -fsSL https://t3.codes/install.sh)
    T3CODE_CHANNEL=stable sh -c "$installer"
    cli=$(t3_cli) || die 'T3 launcher missing after installation'
  fi
  state=$("$cli" status --json) || die 'Cannot read T3 status. Check your T3 CLI version.'
  local configured
  configured=$(python3 -c '
import json, sys
s = json.load(sys.stdin)
if s["service"].get("otherBaseDir"): sys.exit("Another T3 home owns the service")
print(s["service"]["installed"] and s["connect"]["enabled"] and not s["connect"].get("revoked"))
' <<< "$state") || die 'Check T3 status before changing the service'
  if [[ $(loginctl show-user "$user" -p Linger --value) != yes ]]; then
    sudo loginctl enable-linger "$user"
  fi
  if [[ $configured == True ]]; then
    systemctl --user is-enabled --quiet t3code.service || systemctl --user enable t3code.service
    systemctl --user is-active --quiet t3code.service || systemctl --user start t3code.service
  else
    [[ -t 0 ]] || die 'Run ./linux-setup t3 setup from a terminal to authorize this host'
    "$cli" up --connect
  fi
  echo 'Sign into the same T3 Connect account on your phone. For direct Tailscale pairing run ./linux-setup t3 pair.'
  echo 'If the desktop asks, choose Turn off and open to leave the background service in charge.'
  t3_status || warn 'The tunnel can take a minute. Recheck with ./linux-setup t3 status.'
}

t3_status() {
  local cli failed=0
  cli=$(t3_cli) || { echo 'Missing T3 CLI'; return 1; }
  "$cli" --version || failed=1
  [[ $(loginctl show-user "$(id -un)" -p Linger --value) == yes ]] ||
    { echo 'User lingering is off'; failed=1; }
  systemctl --user is-enabled t3code.service || failed=1
  systemctl --user is-active t3code.service || failed=1
  local runtime="${T3CODE_HOME:-$HOME/.t3}/userdata/server-runtime.json"
  if [[ -f $runtime ]] && ! python3 -c '
import json, sys
with open(sys.argv[1]) as f:
    sys.exit(json.load(f).get("serviceManaged") is False)
' "$runtime"; then
    echo 'The service does not own the active T3 server. Quit the desktop, then check again.'
    failed=1
  fi
  "$cli" connect status || failed=1
  if command -v tailscale >/dev/null; then
    tailscale serve status || warn 'Could not check optional Tailscale Serve routes'
  fi
  return "$failed"
}

t3_pair() {
  local cli
  cli=$(t3_cli) || die 'Run ./linux-setup t3 setup first'
  [[ -t 1 ]] || die 'Open a private terminal to display the one-time pairing code'
  tailscale ip -4 >/dev/null || die 'Join this machine to Tailscale with sudo tailscale up first'
  echo 'This publishes T3 at the root of the private Tailscale HTTPS endpoint on port 443.'
  tailscale serve status
  local answer
  read -r -p 'Use this route for T3 and show a private QR code? [y/N] ' answer
  [[ ${answer,,} == y || ${answer,,} == yes ]] || return 0
  "$cli" pair --tailscale || die 'Check Tailscale HTTPS, MagicDNS and operator permissions. See README.md.'
}

t3_power() {
  local file=/etc/systemd/logind.conf.d/80-t3-lid-on-ac.conf
  local config=$'[Login]\nHandleLidSwitchExternalPower=lock'
  if [[ ${XDG_CURRENT_DESKTOP:-} == *GNOME* ]]; then
    gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-ac-type 'nothing'
  else
    echo 'Check AC idle suspend in your desktop power settings.'
  fi
  if ! cmp -s "$file" <(echo "$config"); then
    [[ ! -e $file ]] || die "Review existing settings in $file"
    sudo install -d -m755 /etc/systemd/logind.conf.d
    echo "$config" | sudo tee "$file" >/dev/null
    sudo systemctl reload systemd-logind
  fi
  echo 'Configured logind to lock on lid close on AC. Docked and battery policies are unchanged.'
}
