#!/usr/bin/env bash
set -Eeuo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
source lib/modules/server.sh
ip() { echo '100.70.0.2 dev tailscale0'; }
SSH_CONNECTION='100.70.0.2 5555 100.70.0.3 22' tailscale_session 100.70.0.3
if SSH_CONNECTION='100.70.0.2 5555 192.0.2.1 22' tailscale_session 100.70.0.3; then exit 1; fi
ip() { echo '192.0.2.1 dev eth0'; }
if SSH_CONNECTION='192.0.2.1 5555 100.70.0.3 22' tailscale_session 100.70.0.3; then exit 1; fi
echo 'ok - reject non-tailnet SSH destinations and routes'
if [[ -x /usr/sbin/sshd ]]; then
  ssh-keygen -q -N '' -t ed25519 -f "$work/key"
  printf 'HostKey %s/key\nInclude %s/test.conf\nUsePAM yes\n' "$work" "$work" > "$work/sshd_config"
  sed 's/@TAILSCALE_IP@/100.70.0.3/' lib/modules/sshd.conf > "$work/test.conf"
  for addr in 100.70.0.3 192.0.2.2 2001:db8::1; do
    policy=$(/usr/sbin/sshd -T -f "$work/sshd_config" -C "user=admin,addr=100.70.0.2,laddr=$addr,lport=22,host=host")
    grep -Fxqi 'authenticationmethods publickey' <<< "$policy"
    grep -Fxqi 'permitrootlogin no' <<< "$policy"
    grep -Fxqi 'passwordauthentication no' <<< "$policy"
    if [[ $addr == 100.70.0.3 ]]; then
      if grep -qi '^denyusers' <<< "$policy"; then exit 1; fi
    else
      grep -Fxqi 'denyusers *' <<< "$policy"
    fi
  done
  echo 'ok - OpenSSH effective key and address policy (temporary host key)'
fi
source lib/modules/removal.sh
rpm() { return 0; }
warn() { echo "$*" >&2; }
sudo() { touch "$work/replayed"; }
dnf5() {
  local arg
  for arg; do
    if [[ $arg == --store=* ]]; then
      mkdir -p "${arg#--store=}"
      echo "$transaction_json" > "${arg#--store=}/transaction.json"
    fi
  done
}
transaction_json='{"rpms":[{"action":"Remove","nevra":"firefox-1.0-1.fc44.x86_64"},{"action":"Remove","nevra":"fedora-release-workstation-44-1.noarch"}]}'
if remove_reviewed firefox; then exit 1; fi
[[ ! -e $work/replayed ]]
transaction_json='{"rpms":[{"action":"Remove","nevra":"gnome-software-50.1-1.fc44.x86_64"}]}'
remove_reviewed gnome-software
[[ -f $work/replayed ]]
echo 'ok - reject collateral RPM removals and accept exact matches'

source lib/modules/updates.sh
source lib/modules/kernel-reboot.sh
declare -A selected=([auto_reboot]=false)
apt_upgrade_policy | grep -Fx 'Unattended-Upgrade::Automatic-Reboot "false";'
if apt_service_policy | grep -q ExecStartPost; then exit 1; fi
selected[auto_reboot]=true
apt_service_policy | grep -Fx 'ExecStartPost=/bin/bash /etc/linux-setup/kernel-reboot.sh'
apt_timer_policy 00:00 > "$work/upgrade.conf"
grep -Fxq 'OnCalendar=' "$work/upgrade.conf"
grep -Fxq 'OnCalendar=*-*-* 00:00:00' "$work/upgrade.conf"
grep -Fxq 'RandomizedDelaySec=0' "$work/upgrade.conf"
if kernel_reboot_needed "$work"; then exit 1; fi
touch "$work/reboot-required"
echo libc6 > "$work/reboot-required.pkgs"
if kernel_reboot_needed "$work"; then exit 1; fi
echo linux-image-6.8.0-51-generic >> "$work/reboot-required.pkgs"
kernel_reboot_needed "$work"
rm "$work/reboot-required"
if kernel_reboot_needed "$work"; then exit 1; fi
echo 'ok - midnight update timer and kernel-only reboot policy'

(
  export XDG_STATE_HOME="$work/state"
  source lib/config.sh
  source lib/plan.sh
  profile=server interactive=0 defaults=0 reboot_flag=true
  resolve_profile
  save_profile
  [[ $(saved_profile) == server && ! -e $state_dir/options ]]
  reboot_flag=
  resolve_profile
  [[ ${selected[auto_reboot]} == true ]]
  reboot_flag=false
  resolve_profile
  save_profile
  reboot_flag=
  resolve_profile
  [[ ${selected[auto_reboot]} == false ]]
)
if ./linux-setup plan --profile laptop --auto-reboot >/dev/null 2>&1; then exit 1; fi
if ./linux-setup plan --profile server --auto-reboot --no-auto-reboot >/dev/null 2>&1; then exit 1; fi
echo 'ok - server-only reboot flag persistence and validation'

# Run the actual rollback body against a temporary filesystem with service commands stubbed.
restore_dir="$work/restore-fixture"
mkdir -p "$restore_dir"/{bin,snapshot/ufw,etc/ufw,etc/default,etc/ssh/sshd_config.d}
awk '/^cat > "\$dir\/restore" <<.RESTORE./ { body=1; next }
     body && /^RESTORE$/ { exit }
     body { print }' lib/modules/harden.sh |
  sed -E "s@/etc/(ssh|ufw|default)@$restore_dir/etc/\1@g" > "$restore_dir/snapshot/restore"
test -s "$restore_dir/snapshot/restore"
for executable in ufw sshd systemctl; do
  cat > "$restore_dir/bin/$executable" <<'STUB'
#!/usr/bin/env bash
printf '%s %s\n' "${0##*/}" "$*" >> "$RESTORE_TEST_LOG"
STUB
  chmod +x "$restore_dir/bin/$executable"
done
printf 'old firewall defaults\n' > "$restore_dir/snapshot/defaults"
printf 'old firewall rules\n' > "$restore_dir/snapshot/ufw/user.rules"
printf 'previous SSH policy\n' > "$restore_dir/snapshot/previous"
touch "$restore_dir/snapshot/active"
ssh_policy="$restore_dir/etc/ssh/sshd_config.d/00-linux-setup.conf"
printf 'new SSH policy\n' > "$ssh_policy"
PATH="$restore_dir/bin:$PATH" RESTORE_TEST_LOG="$restore_dir/actions" bash "$restore_dir/snapshot/restore"
cmp "$restore_dir/snapshot/previous" "$ssh_policy"
cmp "$restore_dir/snapshot/defaults" "$restore_dir/etc/default/ufw"
cmp "$restore_dir/snapshot/ufw/user.rules" "$restore_dir/etc/ufw/user.rules"
grep -Fxq 'ufw --force enable' "$restore_dir/actions"
grep -Fxq 'sshd -t' "$restore_dir/actions"
grep -Fxq 'systemctl reload ssh.service' "$restore_dir/actions"
rm "$restore_dir/snapshot/previous" "$restore_dir/snapshot/active"
PATH="$restore_dir/bin:$PATH" RESTORE_TEST_LOG="$restore_dir/actions" bash "$restore_dir/snapshot/restore"
[[ ! -e $ssh_policy ]]
grep -Fxq 'ufw --force disable' "$restore_dir/actions"
echo 'ok - isolated rollback restores SSH and firewall settings'
