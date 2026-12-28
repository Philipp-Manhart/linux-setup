#!/usr/bin/env bash

apt_timer_policy() {
  cat <<TIMER
# managed by linux-setup
[Timer]
OnCalendar=
OnCalendar=*-*-* $1:00
RandomizedDelaySec=0
AccuracySec=1s
Persistent=true
TIMER
}

apt_upgrade_policy() {
  # Ubuntu's generic reboot switch also covers non-kernel packages.
  cat <<'APT'
// managed by linux-setup
APT::Periodic::Enable "1";
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::RandomSleep "0";
Unattended-Upgrade::Automatic-Reboot "false";
APT
}

apt_service_policy() {
  echo '# managed by linux-setup'
  echo '[Service]'
  if [[ ${selected[auto_reboot]} == true ]]; then
    echo 'ExecStartPost=/bin/bash /etc/linux-setup/kernel-reboot.sh'
  fi
}

install_server_updates() {
  local apt=/etc/apt/apt.conf.d/99-linux-setup-upgrades
  local units=/etc/systemd/system hook=/etc/linux-setup/kernel-reboot.sh
  local refresh=$units/apt-daily.timer.d/90-linux-setup.conf
  local upgrade=$units/apt-daily-upgrade.timer.d/90-linux-setup.conf
  local service=$units/apt-daily-upgrade.service.d/90-linux-setup.conf
  local file
  for file in "$apt" "$refresh" "$upgrade" "$service" "$hook"; do
    if sudo test -L "$file"; then die "Refusing to overwrite symbolic link $file"; fi
    if sudo test -e "$file" && ! sudo grep -Eq '^(#|//) managed by linux-setup$' "$file"; then
      die "Refusing to overwrite an unmanaged file at $file"
    fi
  done
  apt_upgrade_policy | sudo install -m 0644 /dev/stdin "$apt"
  apt_timer_policy 23:45 | sudo install -Dm 0644 /dev/stdin "$refresh"
  apt_timer_policy 00:00 | sudo install -Dm 0644 /dev/stdin "$upgrade"
  sudo install -Dm 0644 "$CLI_DIR/lib/modules/kernel-reboot.sh" "$hook"
  apt_service_policy | sudo install -Dm 0644 /dev/stdin "$service"
  sudo systemctl daemon-reload
  sudo systemctl enable apt-daily.timer apt-daily-upgrade.timer
  sudo systemctl restart apt-daily.timer apt-daily-upgrade.timer
}

check_server_updates() {
  local policy timer calendar expected post failed=0
  policy="$(apt-config dump)" || return 1
  while read -r expected; do
    [[ $expected == //* ]] && continue
    grep -Fx "$expected" <<< "$policy" || { echo "Missing APT policy: $expected"; failed=1; }
  done < <(apt_upgrade_policy)
  for timer in apt-daily.timer apt-daily-upgrade.timer; do
    expected=23:45:00
    [[ $timer == apt-daily.timer ]] || expected=00:00:00
    calendar="$(systemctl show "$timer" -p TimersCalendar --value)" || return 1
    [[ $calendar == *"OnCalendar=*-*-* $expected"* && $(systemctl show "$timer" -p RandomizedDelayUSec --value) == 0 ]] ||
      { echo "Check $timer schedule: $calendar"; failed=1; }
  done
  post="$(systemctl show apt-daily-upgrade.service -p ExecStartPost --value)" || return 1
  if [[ ${selected[auto_reboot]} == true ]]; then
    [[ $post == *'/etc/linux-setup/kernel-reboot.sh'* && -r /etc/linux-setup/kernel-reboot.sh ]] || failed=1
  elif [[ $post == *'/etc/linux-setup/kernel-reboot.sh'* ]]; then
    failed=1
  fi
  echo "Expected automatic kernel restart: ${selected[auto_reboot]}"
  return "$failed"
}
