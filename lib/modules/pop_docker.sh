#!/usr/bin/env bash
for package in docker.io docker-compose docker-compose-v2 docker-doc podman-docker containerd runc; do
  if [[ $(dpkg-query -W -f='${db:Status-Status}' "$package" 2>/dev/null || true) == installed ]]; then
    die "Review the installed Docker dependency '$package' before installing Docker CE."
  fi
done
if ! apt-cache show docker-ce >/dev/null 2>&1; then
  docker_key=/etc/apt/keyrings/docker.asc
  pop_apt_key https://download.docker.com/linux/ubuntu/gpg "$docker_key"
  pop_apt_source docker https://download.docker.com/linux/ubuntu noble "$docker_key" stable
  sudo apt-get update
fi
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo systemctl enable --now docker
