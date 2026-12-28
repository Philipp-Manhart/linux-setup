#!/usr/bin/env bash
# managed by linux-setup
set -Eeuo pipefail

kernel_reboot_needed() {
  local runtime=$1
  [[ -f "$runtime/reboot-required" && -r "$runtime/reboot-required.pkgs" ]] &&
    grep -Eq '^linux-image-(unsigned-)?[0-9]' "$runtime/reboot-required.pkgs"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  # The APT service can also be started manually or after missed maintenance.
  [[ $(date +%H) == 00 ]] || exit 0
  kernel_reboot_needed /run || exit 0
  if systemctl is-active --quiet linux-setup-ssh-rollback.timer linux-setup-ssh-rollback.service; then
    echo 'Deferring kernel restart while SSH recovery is armed.'
    exit 0
  fi
  echo 'Ubuntu requests a kernel restart following security maintenance.'
  systemctl --no-block reboot
fi
