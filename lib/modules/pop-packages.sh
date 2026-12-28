#!/usr/bin/env bash

pop_apt_key() {
  local url=$1 destination=$2
  if [[ ! -s $destination ]]; then
    curl -fsSL "$url" -o "$work/apt-key"
    sudo install -Dm0644 "$work/apt-key" "$destination"
  fi
}

pop_apt_source() {
  local name=$1 uri=$2 suite=$3 keyring=$4
  shift 4
  local path="/etc/apt/sources.list.d/$name.sources"
  [[ -e $path ]] && return 0
  printf 'Types: deb\nURIs: %s\nSuites: %s\nComponents: %s\nArchitectures: %s\nSigned-By: %s\n' \
    "$uri" "$suite" "$*" "$(dpkg --print-architecture)" "$keyring" |
    sudo install -Dm0644 /dev/stdin "$path"
}

pop_install_code() {
  local key=/etc/apt/keyrings/linux-setup-microsoft.asc
  if ! apt-cache show code >/dev/null 2>&1; then
    pop_apt_key https://packages.microsoft.com/keys/microsoft.asc "$key"
    pop_apt_source vscode https://packages.microsoft.com/repos/code stable "$key" main
    sudo apt-get update
  fi
  # The repository above already supplies updates.
  printf 'code code/add-microsoft-repo boolean false\n' | sudo debconf-set-selections
  sudo apt-get install -y code
}
