#!/usr/bin/env bash
# Root-only second stage. Ubuntu's default SSH port, UFW and OpenSSH.
set -Eeuo pipefail
export LC_ALL=C
ip=$1
admin=$2
policy=/etc/ssh/sshd_config.d/00-linux-setup.conf
unit=linux-setup-ssh-rollback
[[ "$ip" == "$(tailscale ip -4)" && $admin != root ]]
[[ "$admin" == "$SUDO_USER" ]]
[[ -t 0 ]] || { echo 'Interactive Tailscale SSH session required.' >&2; exit 1; }
[[ "$(sshd -T | awk 'tolower($1)=="port"{print $2}')" == 22 ]] || { echo 'Review nonstandard SSH ports first.'; exit 1; }
grep -q '^IPV6=yes' /etc/default/ufw || { echo 'Enable IPv6 filtering in UFW first.'; exit 1; }
if systemctl is-active --quiet "$unit.timer"; then echo 'Rollback already pending'; exit 1; fi
if [[ -f $policy ]] && ! grep -Fxq '# managed by linux-setup' "$policy"; then
  echo "Refusing to overwrite $policy"; exit 1
fi
umask 077
mkdir -p /var/lib/linux-setup
dir=$(mktemp -d /var/lib/linux-setup/ssh.XXXXXX)
cp -a /etc/ufw "$dir/ufw"
cp -a /etc/default/ufw "$dir/defaults"
if [[ -f $policy ]]; then cp -a "$policy" "$dir/previous"; fi
if ufw status | grep -q '^Status: active'; then touch "$dir/active"; fi
cat > "$dir/restore" <<'RESTORE'
#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")"
policy=/etc/ssh/sshd_config.d/00-linux-setup.conf
if [[ -f previous ]]; then cp -a previous "$policy"; else rm -f "$policy"; fi
cp -a ufw/. /etc/ufw/
cp -a defaults /etc/default/ufw
if [[ -f active ]]; then ufw --force enable; else ufw --force disable; fi
sshd -t && systemctl reload ssh.service
RESTORE
systemd-run --unit="$unit" --on-active=5m /bin/bash "$dir/restore"
echo "Automatic rollback in five minutes. Recovery copy: $dir"
[[ "$ip" =~ ^100[.][0-9]+[.][0-9]+[.][0-9]+$ ]]
sed "s/@TAILSCALE_IP@/$ip/" "$(dirname "$0")/sshd.conf" > "$policy"
sshd -t
sshd -T -C "user=$admin,host=example,addr=192.0.2.1,laddr=192.0.2.2,lport=22" | grep -Fxi 'denyusers *'
sshd -T | grep -Fxi 'authenticationmethods publickey'
systemctl reload ssh.service
ufw default deny incoming
# Prepend before existing provider allow rules, including broad SSH rules.
ufw prepend deny in proto tcp to any port 22
ufw prepend allow in on tailscale0 proto tcp to any port 22
ufw --force enable
ufw status numbered
status=$(ufw status verbose)
grep -Eq '^22/tcp on tailscale0 +ALLOW IN' <<< "$status"
grep -Eq '^22/tcp +DENY IN' <<< "$status"
since=$(date +%s)
echo "From another terminal run ssh -o ControlPath=none $admin@$ip and verify sudo."
read -r -t 210 -p 'After the new login succeeds type confirm, otherwise wait for rollback: ' answer
[[ $answer == confirm && $(date +%s) -lt $((since + 220)) ]]
# A reused SSH connection or a password login must not disarm the timer.
verified=false
while read -r peer; do
  if ip route get "$peer" | grep -qw tailscale0; then verified=true; break; fi
done < <(journalctl --since "@$since" -u ssh.service -o cat --no-pager |
  awk -v user="$admin" '$1=="Accepted" && $2=="publickey" && $4==user {print $6}')
[[ $verified == true ]] || { echo 'No new key login from Tailscale found. Rollback remains armed.'; exit 1; }
systemctl is-active --quiet "$unit.timer"
systemctl stop "$unit.timer"
echo 'Verified new login. Rollback cancelled.'
