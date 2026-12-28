#!/usr/bin/env bash
if ! apt-cache show brave-origin >/dev/null 2>&1; then
  brave_key=/usr/share/keyrings/brave-browser-archive-keyring.gpg
  pop_apt_key https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg "$brave_key"
  curl -fsSL https://brave-browser-apt-release.s3.brave.com/brave-browser.sources -o "$work/brave.sources"
  if [[ ! -e /etc/apt/sources.list.d/brave-browser-release.sources ]]; then
    sudo install -Dm0644 "$work/brave.sources" /etc/apt/sources.list.d/brave-browser-release.sources
  fi
fi
if ! apt-cache show tailscale >/dev/null 2>&1; then
  tailscale_key=/usr/share/keyrings/tailscale-archive-keyring.gpg
  pop_apt_key https://pkgs.tailscale.com/stable/ubuntu/noble.noarmor.gpg "$tailscale_key"
  pop_apt_source tailscale https://pkgs.tailscale.com/stable/ubuntu noble "$tailscale_key" main
fi
sudo apt-get update
sudo apt-get install -y brave-origin tailscale flatpak xdg-utils
sudo systemctl enable --now tailscaled
xdg-mime default brave-origin.desktop x-scheme-handler/http x-scheme-handler/https text/html
source "$CLI_DIR/lib/modules/desktop-apps.sh"
