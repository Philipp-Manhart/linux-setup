#!/usr/bin/env bash

laptop_update_policy() {
  case "$1" in
    fedora)
      printf '%s\n' '# managed by linux-setup' '[commands]' \
        'upgrade_type = default' 'download_updates = yes' 'apply_updates = yes' 'reboot = never'
      ;;
    pop)
      printf '%s\n' '// managed by linux-setup' 'APT::Periodic::Enable "1";' \
        'APT::Periodic::Update-Package-Lists "1";' 'APT::Periodic::Unattended-Upgrade "1";' \
        'Unattended-Upgrade::Origins-Pattern:: "origin=*";' \
        'Unattended-Upgrade::Automatic-Reboot "false";'
      ;;
  esac
}

flatpak_update_service() {
  printf '%s\n' '# managed by linux-setup' '[Unit]' "Description=Update $1 Flatpak apps and runtimes"
  if [[ $1 == system ]]; then
    printf '%s\n' 'Wants=network-online.target' 'After=network-online.target'
  fi
  printf '%s\n' '[Service]' 'Type=oneshot' \
    "ExecStart=/usr/bin/flatpak update --$1 --noninteractive -y"
}

flatpak_update_timer() {
  printf '%s\n' '# managed by linux-setup' '[Unit]' 'Description=Update Flatpaks daily' \
    '[Timer]' 'OnCalendar=daily' 'Persistent=true' 'RandomizedDelaySec=1h' \
    '[Install]' 'WantedBy=timers.target'
}

laptop_updates_manage() {
  local operation=$1
  local ID VERSION_ID
  source /etc/os-release
  local package_policy flatpak_unit=linux-setup-flatpak-update
  local -a package_timers
  local system_units=/etc/systemd/system user_units="$XDG_CONFIG_HOME/systemd/user"

  case "$ID" in
    fedora)
      package_policy=/etc/dnf/automatic.conf.d/90-linux-setup-laptop.conf
      package_timers=(dnf5-automatic.timer)
      ;;
    pop)
      [[ $VERSION_ID == 24.04 ]] || die 'Desktop updates support Pop!_OS 24.04 LTS.'
      package_policy=/etc/apt/apt.conf.d/99-linux-setup-laptop-upgrades
      package_timers=(apt-daily.timer apt-daily-upgrade.timer)
      ;;
    *) die 'Desktop updates support Fedora and Pop!_OS.' ;;
  esac

  if [[ $operation == status ]]; then
    printf 'OS package timers\n'
    systemctl list-timers --all "${package_timers[@]}"
    printf '\nSystem Flatpak timer\n'
    systemctl list-timers --all "$flatpak_unit.timer"
    printf '\nUser Flatpak timer\n'
    systemctl --user list-timers --all "$flatpak_unit.timer"
    return
  fi

  local enabled
  enabled="$(fedora_dev_config_value laptop automatic_updates true)"
  [[ $enabled == true || $enabled == false ]] || die 'Expected a boolean for laptop.automatic_updates.'
  local path
  for path in "$package_policy" "$system_units/$flatpak_unit."{timer,service}; do
    if sudo test -L "$path"; then die "Refusing to overwrite symbolic link $path"; fi
    if sudo test -e "$path" && ! sudo grep -Eq '^(#|//) managed by linux-setup$' "$path"; then
      die "Refusing to overwrite unmanaged file $path"
    fi
  done
  for path in "$user_units/$flatpak_unit."{timer,service}; do
    if [[ -L $path ]]; then die "Refusing to overwrite symbolic link $path"; fi
    if [[ -e $path ]] && ! grep -Fxq '# managed by linux-setup' "$path"; then
      die "Refusing to overwrite unmanaged file $path"
    fi
  done

  if [[ $enabled == false ]]; then
    if [[ -f $user_units/$flatpak_unit.timer ]]; then
      systemctl --user disable --now "$flatpak_unit.timer"
      rm -f -- "$user_units/$flatpak_unit."{timer,service}
      systemctl --user daemon-reload
    fi
    if sudo test -f "$system_units/$flatpak_unit.timer"; then
      sudo systemctl disable --now "$flatpak_unit.timer"
      sudo rm -f -- "$system_units/$flatpak_unit."{timer,service}
      sudo systemctl daemon-reload
    fi
    if sudo test -f "$package_policy"; then
      if [[ $ID == fedora ]]; then sudo systemctl disable --now "${package_timers[@]}"; fi
      sudo rm -f -- "$package_policy"
    fi
    return 0
  fi

  if [[ $ID == fedora ]]; then
    sudo dnf install -y dnf5-plugin-automatic flatpak
  else
    sudo apt-get install -y unattended-upgrades flatpak
  fi
  laptop_update_policy "$ID" | sudo install -Dm0644 /dev/stdin "$package_policy"
  flatpak_update_service system | sudo install -Dm0644 /dev/stdin "$system_units/$flatpak_unit.service"
  flatpak_update_timer | sudo install -Dm0644 /dev/stdin "$system_units/$flatpak_unit.timer"
  flatpak_update_service user | install -Dm0644 /dev/stdin "$user_units/$flatpak_unit.service"
  flatpak_update_timer | install -Dm0644 /dev/stdin "$user_units/$flatpak_unit.timer"
  sudo systemctl daemon-reload
  systemctl --user daemon-reload
  sudo systemctl enable --now "${package_timers[@]}" "$flatpak_unit.timer"
  systemctl --user enable --now "$flatpak_unit.timer"
}
