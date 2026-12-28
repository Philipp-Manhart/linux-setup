#!/usr/bin/env bash
log "Installing Docker Engine, Compose and Buildx"
docker_conflicts=(
  docker
  docker-client
  docker-client-latest
  docker-common
  docker-latest
  docker-latest-logrotate
  docker-logrotate
  docker-selinux
  docker-engine-selinux
  docker-engine
  podman-docker
)
installed_conflicts=()
for pkg in "${docker_conflicts[@]}"; do
  rpm -q "$pkg" >/dev/null 2>&1 && installed_conflicts+=("$pkg")
done
if (( ${#installed_conflicts[@]} > 0 )); then
  die "Docker package conflicts require review: ${installed_conflicts[*]}"
fi
if [[ ! -f /etc/yum.repos.d/docker-ce.repo ]]; then
  sudo dnf config-manager addrepo \
    --from-repofile https://download.docker.com/linux/fedora/docker-ce.repo
fi

sudo dnf install -y \
  docker-ce \
  docker-ce-cli \
  containerd.io \
  docker-buildx-plugin \
  docker-compose-plugin

sudo systemctl enable --now docker
