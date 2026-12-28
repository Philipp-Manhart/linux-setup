# Ubuntu Server baseline and rollout plan

Target Ubuntu Server 24.04 or 26.04 LTS, on a VPS or physical home server. Start with a non-root sudo account. Choose disk encryption and an unlock strategy during installation. A cloud image may have provider-specific firewall, SSH, key and cloud-init settings. Review those before restricting access.

## What changes from stock Ubuntu

| Area | Stock or provider image | Server profile |
|---|---|---|
| Administration | Ubuntu [locks the root password](https://ubuntu.com/server/docs/how-to/security/user-management/) by default. Some VPS images provision root keys. | Require a sudo user and explicitly deny root SSH. No shared user or password is generated. |
| SSH | [OpenSSH](https://ubuntu.com/server/docs/how-to/security/openssh-server/) may be absent on a console install. Cloud images often enable it with injected keys. | Use standard OpenSSH on TCP 22 over the machine's Tailscale IPv4 address. Require public keys and disable password, keyboard-interactive and X11 access. |
| Network | [UFW is initially disabled](https://ubuntu.com/server/docs/how-to/security/firewalls/) on a standard installation. Provider rules vary. | Enable UFW, default-deny incoming, allow SSH via tailscale0 and deny other SSH. Keep existing service rules. Review every existing allow rule. |
| Private access | Tailscale typically needs installation and enrollment. | Install from the signed Tailscale repository when absent. Join interactively. Restrict admin identities in the tailnet separately. |
| Application confinement | [AppArmor normally loads by default](https://ubuntu.com/server/docs/how-to/security/apparmor/). | Check the kernel flag. Stop if disabled. Review loaded profiles with `sudo aa-status`. |
| Patching | [Daily unattended security updates](https://documentation.ubuntu.com/security/security-updates/) are standard on recent Ubuntu Server installations. | Refresh package lists at 23:45 and start unattended upgrades at 00:00 local time. Reboots default to manual. Keep the configured APT origins and review third-party packages separately. |
| Workloads | Optional software depends on install choices and vendor. | Add Git and btop. Leave Docker, Coolify, reverse proxies, databases, public ports, monitoring and backup services to each host. |

## Midnight maintenance

The server uses the system timezone shown by `timedatectl`. Systemd overrides replace the stock randomized APT schedules. Missed runs catch up at boot. The scheduled job follows Ubuntu’s [unattended upgrade origins](https://ubuntu.com/server/docs/how-to/software/automatic-updates/), which can include additional repositories on customized images.

```bash
./linux-setup plan --profile server --auto-reboot
./linux-setup install --profile server --auto-reboot
# On an existing server, disable automatic restarts again
./linux-setup server maintenance --no-auto-reboot
```

The flags persist per machine for the installing user. Use `server maintenance --dry-run` to preview the saved policy, `server maintenance --auto-reboot` to enable kernel restarts, or `server maintenance --defaults` to restore the value in machine.toml. The maintenance command only applies the APT timers and reboot policy. The SSH and firewall handoff belongs to the full server profile.

With automatic restarts enabled, the APT post-upgrade hook reboots during 00:00–00:59 only when Ubuntu has created `/run/reboot-required` and listed a versioned kernel image in `/run/reboot-required.pkgs`. A pending kernel request from an earlier update also qualifies. The hook skips reboots during SSH recovery or if the job finishes outside that hour. Non-kernel requests stay manual. The general unattended-upgrades reboot option stays off to enforce this restriction.

A restart interrupts workloads and logged-in sessions. Enable it only if the host can boot without manual intervention, including disk unlock. Verify the next scheduled runs with `systemctl list-timers apt-daily.timer apt-daily-upgrade.timer` and review results with `journalctl -u apt-daily-upgrade.service`.

## Safe rollout

1. Confirm console recovery and a working sudo account. Install your SSH public key on the server. Keep the private key on the client. If OpenSSH is absent, the console flow checks for a nonempty authorized_keys file and enables filtering before installing the daemon.
2. Restrict the tailnet to the admin identities and server devices you trust. A new tailnet can start with an [allow-all policy](https://tailscale.com/docs/reference/examples/acls). The installer does not change organization-wide rules. Use ordinary SSH over Tailscale with its separate SSH feature disabled.
3. Run `./linux-setup install --profile server`. Complete enrollment. Existing SSH access is left in place for this stage. The command exits with instructions when a new session is required.
4. Keep that session open. From the client run `ssh -o ControlPath=none USER@TAILSCALE_IPV4`, return to the checkout and run `./linux-setup apply`. The installer verifies the destination and peer route, saves SSH and UFW settings under `/var/lib/linux-setup/`, and arms a five-minute systemd rollback before applying restrictions. It checks SSH syntax before reloading.
5. Open another fresh connection as instructed, verify sudo and type `confirm` in the previous session. The installer checks the SSH journal for a new public-key login over the tailnet before cancelling rollback. Connection reuse will not count. If verification fails, let the timer restore the previous policy. Do not reboot while the transient timer is armed.
6. Run `./linux-setup doctor`. Verify that a new connection through the public and LAN addresses fails while a new Tailscale login works. Remove public SSH ingress from the provider firewall after verification. Review `sudo ufw status numbered`, `sudo ss -lntup` and `sudo unattended-upgrade --dry-run --debug`.

The SSH drop-in pins the Tailscale IPv4 address. Keep console access for device deletion, IP changes, key expiration or a broken tailnet. The recovery script is `sudo bash /var/lib/linux-setup/ssh.XXXXXX/restore` using the exact path printed during setup. It restores the previous SSH and firewall configuration, which may reopen public access. A repeat apply requires a fresh login check again.

## Recovery and network exposure

Use `./linux-setup server recovery` to check Tailscale login state, reported key expiry, and whether the current Tailscale IPv4 address matches the SSH configuration. The command also shows whether the rollback timer or service is active. If access fails, use the physical console at home or the provider's recovery console on a VPS. Test rollback and a clean reboot from the recovery console before relying on remote-only access.

Set `[server.exposure].allowed_ports` for each host. Entries use `tcp/PORT` or `udp/PORT`. For example, a public HTTPS host might allow `["tcp/443"]`, while a private-only server starts with an empty list. Use `FEDORA_DEV_CONFIG_FILE=/path/to/host.toml` to keep different policies on individual machines. The file can be a copy of the repository defaults with only the required per-host edits.

The audit checks non-loopback host sockets and port bindings from the local rootful Docker daemon. It recognizes the host's own Tailscale addresses and the managed SSH policy. A Docker publication of TCP 22 is reported even when the host SSH daemon is protected. Unexpected bindings fail `security check` and appear as findings during install or `doctor`. The list does not add firewall rules or prove reachability. Verify intentional exposure from outside the tailnet, including router forwarding at home and provider firewall rules on a VPS. Inspect rootless Docker, Swarm ingress and reverse proxies separately.

## Per-host decisions

Use [Tailscale's Ubuntu firewall guidance](https://tailscale.com/docs/how-to/secure-ubuntu-server-with-ufw) for network review. Keep admin dashboards private. A workload that serves public traffic needs its own firewall and authentication review. [Docker published ports can bypass UFW](https://docs.docker.com/engine/network/packet-filtering-firewalls/). Check bindings, IPv6 and provider rules after deploying any platform.

Before production, test enrollment, failed authentication, timed rollback, successful confirmation, reboot persistence and repeat apply in disposable Ubuntu guests. Validate both the console-only and cloud-image path. No live server was provisioned during development.

## Storage and performance

The Ubuntu server profile runs the same tuning step as `./linux-setup optimize`. Use the standalone command to change performance settings without repeating SSH hardening. The first server install updates the APT package index first. On an existing server, refresh the index if package installation fails.

```bash
./linux-setup storage check
./linux-setup storage check --privileged
./linux-setup performance check
./linux-setup optimize --dry-run
./linux-setup optimize --dry-run --zram --bbr --docker-logs
./linux-setup optimize
```

The checks and dry run work on Fedora too. A preview describes the host where it runs. The apply command requires Ubuntu 24.04 or 26.04 on a VM or physical host. It preserves all existing filesystems, partitions, LVM allocations, swap and mount options. For a fresh general-purpose host, start with ext4. Choose redundant storage, a separate ZFS pool or snapshot-capable filesystems during provisioning when the workload calls for them.

### Default behavior

- Inspect local mounts and report utilization. The storage check exits with 0 for normal usage, 1 for warning (80%) and 2 for critical (90%). Server diagnostics include this check. These thresholds do not send background notifications. Btrfs subvolumes can share capacity.
- Use `--privileged` for read-only LVM inventory and SMART health queries where installed. Review volume-group free space before sizing application data. No volume is automatically extended.
- Enable the distribution's fstrim timer if a mounted supported filesystem advertises discard. Leave mount options alone. Check the actual schedule with `systemctl list-timers fstrim.timer`.
- On detected physical hardware with disks, install smartmontools and enable the SMART service. Check the daemon journal for drive support. VM and unknown environments skip this step.
- Limit persistent journal storage according to the filesystem containing /var/log. The limits are 250 MiB below 25 GiB, 500 MiB below 100 GiB, 1 GiB below 500 GiB and 2 GiB otherwise. Compress entries and use 30 days of retention. Restart journald only when changing its configuration. Older archived logs may be discarded.
- Set APT periodic autoclean to seven days for stale package archives. No automatic removal of installed packages, Docker images or volumes.

### Optional tuning

The flags request persistent host settings. To reproduce them on future machines, edit [machine.toml](machine.toml). Omitting a flag later leaves previously applied settings in place.

| Option | Effect |
|---|---|
| `--zram` or `server.memory.zram = true` | Install systemd-zram-generator for the next boot. Target 50% of RAM capped at 4 GiB with swap priority 100. Skip active ZRAM or zswap and reject conflicting generator configuration. Auto mode only recommends ZRAM on machines up to 8 GiB. |
| `--bbr` or `server.network.congestion_control = "bbr"` | Select BBR at the next boot if already available. No kernel module loading or changes to network buffers. |
| `--docker-logs` or `server.logging.docker_logs = true` | Requires an existing rootful Docker Engine with the standard daemon configuration path. Merge and validate the local log driver with three 10 MiB files per container. Custom drivers or unsupported options stop the change. Plan a daemon restart and recreate containers when convenient. |

The installer saves replaced files under /var/backups/linux-setup. For rollback, restore the previous file or remove the newly created managed drop-in named in the preview and restart the corresponding service or reboot. Existing packages and enabled timers stay installed. Consult [Ubuntu's ZRAM configuration](https://manpages.ubuntu.com/manpages/noble/man5/zram-generator.conf.5.html), [journal limits](https://manpages.ubuntu.com/manpages/noble/man5/journald.conf.5.html) and [Docker's local logging driver](https://docs.docker.com/engine/logging/drivers/local/).

### Measuring a change

Run `./linux-setup benchmark --directory /path/on/target/filesystem` when the host is quiet. This explicit command writes 64 MiB to a temporary file and syncs it before deletion. It requires at least 1 GiB available. The result is a short sequential-write sample affected by cache and virtualization. Avoid memory-backed directories when comparing physical disks. Measure the actual application's latency and throughput before retaining optional tuning.

## Tailnet access policy

Use the [Tailscale policy template](config/tailscale-policy.json) as a starting point for the tailnet policy editor. Replace both occurrences of `admin@example.com` with your actual sign-in identity. Add additional administrator identities and tests as needed. Assign `tag:vps` or `tag:home-server` to each server. The template permits TCP 22 from the administrators and includes tests for allowed SSH, blocked HTTPS, and blocked SSH between servers. OpenSSH still requires each administrator's authorized public key.

For an existing tailnet, merge the relevant entries and review the full policy for overlapping grants or ACLs. Tailscale permissions are additive, so an existing broad allow can defeat these restrictions. Save a copy of the active policy first. Validate the tests in the Tailscale policy editor and verify a fresh login over Tailscale before closing provider SSH ingress. The installer distributes the template locally. Policy changes and device tagging happen in your Tailscale account. [Tailscale grants and tests](https://tailscale.com/docs/reference/syntax/policy-file)

## Security audit and maintenance alerts

```bash
./linux-setup security check --profile server
```

On an installed server, `security check` uses the remembered profile. The audit prints local TCP and UDP listeners, UFW rules and IPv6 status, effective SSH policy checks, loaded AppArmor profiles, and port mappings from the system Docker daemon when present. Review wildcard bindings and Docker mappings against the provider firewall and an external connectivity test. Rootless and remote Docker daemons require a separate inventory. [Docker firewall documentation](https://docs.docker.com/engine/network/packet-filtering-firewalls/)

The audit shows the last successful scheduled APT upgrade check and package index refresh, configured unattended-upgrade origins, cached Ubuntu security origins, recent update logs and pending reboot requests. The upgrade timestamp includes successful runs with zero upgrades. It does not certify that third-party software is patched. [Ubuntu automatic updates](https://ubuntu.com/server/docs/how-to/software/automatic-updates/)

To get alerts off the server, create a daily Healthchecks.io check scheduled for **02:00 in the server timezone**, with a grace period such as 30 minutes, and connect your notification channel. Then run:

```bash
./linux-setup security heartbeat enable
systemctl list-timers linux-setup-patch-health.timer
journalctl -u linux-setup-patch-health.service
```

Enter the UUID ping URL at the hidden prompt. The token is stored in a root-only file on the server and passed to the service as a systemd credential. The timer reports failure if the midnight upgrade check did not succeed or the package index refresh is stale. A missed ping lets the external service alert on downtime. It sends a success or failure signal without uploading logs. Disable it with `./linux-setup security heartbeat disable`. [Healthchecks.io failure signals](https://healthchecks.io/docs/signaling_failures/)
