#!/usr/bin/env bash
source "$CLI_DIR/lib/modules/removal.sh"
if [[ ! -f /etc/yum.repos.d/brave-browser.repo ]]; then
  sudo dnf config-manager addrepo --from-repofile=https://brave-browser-rpm-release.s3.brave.com/brave-browser.repo
fi
sudo dnf install -y brave-origin tailscale flatpak firewalld python3-gobject ptyxis dconf xdg-utils
sudo systemctl enable --now firewalld tailscaled
[[ $(getenforce) == Enforcing ]] || warn 'SELinux is not enforcing. Review before changing policy.'
xdg-settings set default-web-browser brave-origin.desktop
source "$CLI_DIR/lib/modules/desktop-apps.sh"
remove_reviewed gnome-software gnome-software-fedora-langpacks
