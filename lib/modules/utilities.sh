#!/usr/bin/env bash
mapfile -t utilities < <(fedora_dev_config_list laptop extra_packages)
if [[ $profile == pop ]]; then
  sudo apt-get install -y tree bat ripgrep fd-find fzf
elif (( ${#utilities[@]} )); then
  sudo dnf install -y -- "${utilities[@]}"
fi
mise use -g lazydocker@latest
mise reshim
