# Personal Linux setup

Choose Fedora Workstation with GNOME or Pop!_OS with COSMIC for a laptop. Use the Ubuntu Server profile for a headless host. Run as a normal user with sudo. Keep the checkout in place because the installed laptop shortcuts call it directly.

## First run

Install Git with `sudo dnf install git` or `sudo apt-get update && sudo apt-get install git` if needed.

```bash
git clone https://github.com/Philipp-Manhart/linux-setup.git ~/Code/linux-setup
cd ~/Code/linux-setup
./linux-setup profiles
```

On Fedora Workstation, run these from your GNOME desktop.

```bash
./linux-setup plan --profile laptop
./linux-setup install --profile laptop --interactive
```

On [Pop!_OS 24.04 LTS](https://system76.com/download-pop/), run these from your COSMIC desktop.

```bash
./linux-setup plan --profile pop
./linux-setup install --profile pop --interactive
```

On Ubuntu Server, first read the [access and recovery steps](SERVER.md). Keep a provider or physical console available throughout setup.

```bash
./linux-setup plan --profile server
./linux-setup install --profile server
```

Server security updates start daily at 00:00 in the server’s timezone. Use `--auto-reboot` to allow a required kernel restart during the midnight hour or `--no-auto-reboot` to keep restarts manual (default). See [midnight maintenance](SERVER.md#midnight-maintenance).

The first server pass deliberately stops before restricting an existing public SSH connection. Reconnect to the Tailscale IPv4 address with a public key and run `./linux-setup apply`. The final step requires a second, fresh login.

## Add a T3 Code host

On an existing machine, quit the T3 desktop app and run these as your regular user from this checkout. You need systemd, curl, tar, Python 3 and sudo.

```bash
./linux-setup t3 setup
./linux-setup t3 status
```

Follow the sign-in link on a trusted device. Sign in with the same T3 Connect account on your phone and select the new machine under **Settings → Environments**. Install and sign in to your preferred agent CLI on each host. To check the destination, ask the agent to run `hostname` over mobile data.

For a new installation, select **T3 Code background service** during `install --interactive` on laptop, Pop!_OS or server. This saves `t3_host` for future apply and doctor runs. The default is off. Server setup completes the SSH hardening checks first. Standalone `t3 setup` only configures T3 and leaves saved profile choices alone.

Setup reuses the installed T3 CLI or installs the [official stable CLI](https://t3.codes/docs/install). It enables user lingering and the [background service](https://t3.codes/docs/background-service). An already configured host keeps its release, sessions and running server. The desktop app is optional. If prompted on reopening it, choose **Turn off and open**. The first tunnel check can take a minute. Use `./linux-setup t3 status` to recheck. T3 Connect grants remote control to your account, so enable approval for new devices under Sharing & access.

### Optional private route and laptop power

- For an independent [Tailscale connection](https://t3.codes/docs/remote-access), join both devices to the same tailnet with MagicDNS and HTTPS enabled. The full profiles install Tailscale. Run `sudo tailscale up` if needed. If you want this user to administer Tailscale, grant operator access with `sudo tailscale set --operator="$USER"`. Run `./linux-setup t3 pair` in a private terminal, review the existing port 443 routes, confirm and scan the QR code on the phone. Serve persists after pairing. Do not share the code.
- On a laptop, run `./linux-setup t3 power` to lock on lid close while plugged in and disable GNOME idle suspend on AC. Check idle suspend separately on COSMIC. Battery and docked policies stay unchanged. Keep the laptop ventilated. After a reboot, encrypted disks may still require local unlocking.

## Hardware-aware server tuning

Run `./linux-setup storage check` and `./linux-setup performance check` for read-only diagnostics. Use `./linux-setup optimize --dry-run` to preview Ubuntu server settings. The server profile applies journal limits, APT cache maintenance and supported storage services. ZRAM, BBR and Docker log changes are opt-in. See [storage and performance](SERVER.md#storage-and-performance) for options, benchmark limits and recovery.

## Choices and repeat runs

[Machine defaults](machine.toml) use one-line strings, arrays and booleans. [The profile resolver](lib/plan.sh) supplies both previews and execution. Install and apply run the same modules. The default profile before first use is laptop. An explicit profile is recommended on a new host.

| Command | Effect |
|---|---|
| `./linux-setup plan --interactive` | Preview optional choices without saving them |
| `./linux-setup install --profile laptop` | Use saved choices, falling back to repository defaults |
| `./linux-setup apply --interactive` | Review choices again and confirm before changes |
| `./linux-setup apply --defaults` | Clear local choices and apply repository defaults |
| `./linux-setup apply --dry-run` | List selected components and cleanup candidates |
| `./linux-setup update-self` | Fast-forward this checkout |
| `./linux-setup apply` | Reapply the selected configuration after pulling changes |
| `./linux-setup update` | Update OS packages, both default Flatpak installations, and selected development tools |
| `./linux-setup doctor` or `diff` | Check selected requirements and exit nonzero on missing checks |
| `./linux-setup security check` | Report security settings for the remembered profile |
| `./linux-setup firmware` | List available firmware updates on Fedora |

Per-user state under `~/.local/state/linux-setup/` records the selected profile and interactive answers before the first installation step. A failed install can be retried with `apply`. It can leave partial changes. Turning off an option stops managing it. It does not uninstall it, revoke existing privileges or delete data. Explicit Fedora cleanup is the exception. Diagnostics cover selected requirements and do not compare every file or package version.

The smaller Fedora presets still run. `minimal` sets up Fish, Starship, zoxide, JetBrains Mono Nerd Font, mise, stable Rust, Git, Git LFS, GitHub CLI and btop. `web` adds Node.js, TypeScript, pnpm and Bun. `data` adds Python and uv to minimal. `full` is a compatibility name for laptop.

## Reuse dependency caches across agent sessions

Laptop setup configures per-user Python caches for uv and pip alongside the existing npm, Go and Bun caches. To use the same defaults from an Ubuntu Server login, remote job or other shell without loading the laptop environment, wrap your normal command.

```bash
./linux-setup cache run codex
./linux-setup cache run uv sync
```

The wrapper uses the calling account's caches and honors existing overrides. pnpm and Cargo continue using their usual per-user stores. Keep worktrees and the uv cache on the same filesystem where possible so uv can link cached files efficiently. Dependency caches are reusable across sessions. Build artifacts, project lockfiles and credentials are handled by the tools and projects that own them. [uv caching](https://docs.astral.sh/uv/concepts/cache/)

## Automatic laptop updates

Both laptop profiles enable background package updates. Fedora uses [DNF5 Automatic](https://dnf5.readthedocs.io/en/latest/dnf5_plugins/automatic.8.html) for regular RPM upgrades. Pop!_OS uses [APT unattended upgrades](https://ubuntu.com/server/docs/how-to/software/automatic-updates/) and allows updates from configured repositories, including Pop!_OS and any third-party APT sources you enable. Package holds, pinning and unattended-upgrade exclusions still apply. The updater settings keep system reboots manual.

The default system and per-user Flatpak installations each have a daily timer for apps and runtimes. The user timer runs while your user session is available. If a scheduled run is missed, systemd can catch it up when the timer next starts. GNOME Software, Bazaar and COSMIC Store are independent of these timers.

Run these from the laptop’s desktop session.

```bash
./linux-setup desktop updates apply
./linux-setup desktop updates status
```

Set `[laptop].automatic_updates = false` in [machine.toml](machine.toml) and run `desktop updates apply` to remove this repo’s update configuration. Pop!_OS then follows its distro and existing administrator APT policies. Use `journalctl -u linux-setup-flatpak-update.service` and `journalctl --user -u linux-setup-flatpak-update.service` for Flatpak logs. Use `./linux-setup update` for on-demand updates, including mise and configured developer tools. VS Code Marketplace extensions, AppImages and firmware follow their own update paths.

## Pop!_OS 24.04 LTS with COSMIC

The `pop` laptop profile shares the Fedora profile’s development tools, VS Code configuration, and core apps. System packages use APT. LocalSend and Bazaar use Flatpak. Bazaar handles Flatpak and AppStream links, and the stock COSMIC Store remains installed. The Fedora RPM cleanup list and GNOME extensions are specific to Fedora.

The COSMIC configuration applies dark mode and the repository wallpaper. It defaults to a German keyboard when you have no saved keyboard layout. Replaced settings are copied to the local recovery directory. Configure panel layout, auto-tiling and shortcuts such as Super+T, Super+B and Super+F in COSMIC Settings. [COSMIC keyboard shortcuts](https://support.system76.com/support/pop-cosmic-keyboard-shortcuts)

## Fedora Workstation 44

Use disk encryption during OS installation. The setup enables firewalld, checks SELinux and leaves firmware, disk encryption and Secure Boot changes to the operator.

| Default | Installed or configured |
|---|---|
| Apps | Brave Origin as default browser, VS Code, Tailscale, LocalSend and Bazaar |
| Software management | Bazaar handles Flatpak and AppStream links. GNOME Software is removed after checking the replacements. DNF remains responsible for RPMs and OS updates. |
| Development | Both language presets, Go, Docker Engine, Compose and Buildx. Tool versions follow latest stable releases available through mise, npm and uv. Fedora's Python stays in place. |
| Editor | Default, Web Development and Python & Data profiles with Datsumi, Astral ty and PDF support. Datsumi uses a checksummed release when missing. DBCode is absent from the managed list. |
| GNOME | Adwaita dark, WhiteSur-dark icons, repository wallpaper, German keyboard, Noto fonts, empty favorites, battery percentage, Blur My Shell, NextPinP, workspace, power, Files and Ptyxis settings |

Buildx builds Docker images and Compose runs multi-container projects. The [Docker packages](https://docs.docker.com/engine/install/fedora/) include both. Podman already on Fedora is left alone. There is no PostgreSQL setup, native build suite, mobile SDK or personal project cloning in the default path. Compiling native dependencies may require installing a linker or development libraries later.

### Optional choices

- Stock application cleanup defaults on. The other options below default off.
- CLI tools add fastfetch, tree, bat, ripgrep, fd, fzf and LazyDocker.
- Extra editor extensions add Atom One Dark and the web and data lists in the configuration.
- Android adds a JDK, command-line SDK, platform 36 and build tools for React Native projects. Accept the licenses interactively. Projects supply their own React Native versions.
- Docker group access permits running Docker without sudo and [grants root-level privileges](https://docs.docker.com/engine/install/linux-postinstall/).
- Codex adds the CLI, editor extension and recursive personal skills links. OpenCode is a separate choice.

### Cleanup and preservation

The removal list comes from the original Fedora image and the laptop's DNF history. It covers LibreOffice Writer, Impress and Calc, GNOME Boxes, Calendar, Camera, Connections, Maps, Weather, Clocks, Contacts, Logs, Calculator, Characters, System Monitor, Disk Usage Analyzer, Tour, Color Manager, parental controls, typing booster, Media Writer, Showtime, Decibels and Firefox. Font Viewer was reinstalled and stays. Third-party apps removed in the past are outside this policy.

The installer stages each removal with DNF5, disables automatic dependency cleanup and checks the resolved RPMs before replay. Firefox stays if removing it changes Fedora's Workstation identity. Writer's allowlist includes email merge and unoconv. Unsafe optional transactions are skipped with a warning. A blocked GNOME Software removal stops the install. Review the plan before applying on an existing computer.

Selected configuration files and GNOME settings are copied to a timestamped private directory under `~/.local/state/linux-setup/backups/` before changes. Restore individual files from their mirrored paths if needed. Review dconf snapshots before loading them. Managed settings can replace local values. Other VS Code JSON settings and unrelated keybindings are merged. Invalid settings JSON stops the merge. These copies are local recovery aids only. No recurring or remote backups are configured.

### Personal settings and login

[GNOME preferences](desktop/gnome/preferences.ini) include Super+Q to close, Super+1–4 for workspaces, Super+F for Files, Super+B for Brave, Alt+Tab for individual windows and Super+Shift+S/R for capture and recording. Super+T launches Ptyxis unless already assigned. Hardware display layouts, disabled idle timeout and shortcuts for absent apps are deliberately excluded.

1. Log out and back in for Fish, group changes and GNOME extension discovery.
2. Run `sudo tailscale up` and sign in. Review the tailnet access policy.
3. Join the existing Brave Sync chain in Brave, enable extension sync and verify Bitwarden. Sign into the browser extension separately. No vault, chain code or browser profile is stored here.
4. Use `./linux-setup auth github` or `./linux-setup auth codex` as needed. Run `./linux-setup doctor`.

### Codex skills

`./linux-setup skills sync` clones or fast-forwards the configured repository under `~/Code/skills` and links every directory containing a SKILL.md into `~/.local/share/codex/skills`. This includes nested and unpublished directories. Use unique skill directory names. Local edits prevent pulling. Conflicting targets are preserved with a `.before-linux-setup` suffix.

`./linux-setup skills link-local` only links an existing tree. The Codex option selects this mode for a local directory without Git metadata. On a fresh machine, the remote must contain the configured branch and skills. Choose a private remote for unpublished material. No push is performed.

## Tests

Run `make test`. The Fedora integration test uses a temporary home, private D-Bus session and stubbed package managers. The OpenSSH test evaluates a temporary configuration and host key. Neither exercise validates a complete installation on a fresh machine. Test all target operating systems in disposable VMs before relying on them for a reinstall or remote-only host.
