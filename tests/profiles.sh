#!/usr/bin/env bash
# Exercise real dispatch and file generation, without network, sudo or the
# caller's D-Bus session. Do not execute package managers or browser settings.
set -Eeuo pipefail
cd "$(dirname "$0")/.."
root=$PWD
sandbox=$(mktemp -d)
trap 'rm -rf -- "$sandbox"' EXIT
bin="$sandbox/bin"
mkdir "$bin"
cat > "$bin/stub" <<'STUB'
#!/usr/bin/env bash
echo "${0##*/} $*" >> "$LOG"
case "${0##*/}" in
  sudo) if [[ $1 == test ]]; then exit 1; fi ;;
  rpm) exit 1 ;;
  getenforce) echo Enforcing ;;
  fc-match) echo 'JetBrainsMono Nerd Font' ;;
  code) echo philipp-manhart.datsumi ;;
  uv) if [[ $1 == python && $2 == list ]]; then echo '[{"implementation":"cpython","variant":"default","version":"3.14.2"}]'; fi ;;
  gnome-shell) echo 'GNOME Shell 50.0' ;;
  curl|dnf5) exit 44 ;;
esac
STUB
chmod +x "$bin/stub"
for name in sudo mise uv npm git rpm flatpak fc-match getenforce code xdg-settings xdg-mime gnome-shell curl dnf5 systemctl; do
  ln -s stub "$bin/$name"
done
cli() {
  env -i HOME="$sandbox/home" USER="$(id -un)" PATH="$bin:/usr/bin" LOG="$sandbox/log" \
    XDG_CURRENT_DESKTOP=GNOME XDG_RUNTIME_DIR="$sandbox/runtime" \
    dbus-run-session -- "$root/linux-setup" "$@"
}
mkdir -p "$sandbox/home" "$sandbox/runtime"
chmod 700 "$sandbox/runtime"
cli install --profile laptop --dry-run > "$sandbox/out"
grep -q 'Brave Origin' "$sandbox/out"
! grep -Eq 'Codex|Android|PostgreSQL|OpenCode' "$sandbox/out" || exit 1
[[ ! -e "$sandbox/log" && ! -e "$sandbox/home/.local/state/linux-setup" ]]
cli plan --interactive <<< $'n\ny\ny\nn\nn\ny\ny\nn' > "$sandbox/out"
grep -q 'OpenCode' "$sandbox/out"
grep -q 'Codex' "$sandbox/out"
! grep -q 'Remove if safe' "$sandbox/out" || exit 1
echo 'ok - interactive previews do not mutate saved choices'
# The integration run below targets Fedora as an unprivileged user.
if [[ $(id -u) != 0 && -f /etc/fedora-release ]] && command -v fish >/dev/null; then
  cd "$sandbox/home"
  mkdir -p .config/Code/User/globalStorage .local/share/icons/WhiteSur-dark .local/share/gnome-shell/extensions/{blur-my-shell@aunetx,nextpinp@leonid.nasedkin}
  touch .local/share/icons/WhiteSur-dark/index.theme
  echo 'old settings' > .config/starship.toml
  echo '{"userSetting":true}' > .config/Code/User/settings.json
  echo '{"userDataProfiles":[{"name":"Python & Data","location":"abc"},{"name":"Web Development","location":"def"}]}' > .config/Code/User/globalStorage/storage.json
  cli install --profile web > "$sandbox/out"
  grep -q typescript@latest "$sandbox/log"
  ! grep -Eq 'docker|uv@|code --' "$sandbox/log" || exit 1
  grep -Rqx 'old settings' .local/state/linux-setup/backups
  cli plan > "$sandbox/out"
  grep -q 'Installation plan: web' "$sandbox/out"
  : > "$sandbox/log"
  cli install --profile data > "$sandbox/out"
  grep -q 'uv python install 3.14.2' "$sandbox/log"
  ! grep -Eq 'typescript|docker' "$sandbox/log" || exit 1
  cli install --profile laptop --interactive <<< $'n\ny\nn\nn\nn\nn\nn\nn\ny' > "$sandbox/out"
  cli apply > "$sandbox/out"
  grep -q 'lazydocker@latest' "$sandbox/log"
  grep -q 'docker-buildx-plugin' "$sandbox/log"
  ! grep -Eq 'codex@|postgres|usermod -aG|dnf5 .*remove|dbcode' "$sandbox/log" || exit 1
  jq -e '.userSetting and (has("workbench.colorTheme")|not)' .config/Code/User/settings.json >/dev/null
  [[ $(wc -l < .config/gtk-3.0/bookmarks) == 1 ]]
  mkdir -p Code/skills/nested/test
  touch Code/skills/nested/test/SKILL.md
  cli apply --interactive <<< $'n\nn\ny\nn\nn\ny\ny\nn\ny' > "$sandbox/out"
  grep -q 'openai.chatgpt' "$sandbox/log"
  grep -q 'akamud.vscode-theme-onedark' "$sandbox/log"
  grep -q 'opencode-ai@latest' "$sandbox/log"
  [[ -L .local/share/codex/skills/test ]]
  echo 'ok - isolated Fedora dispatch, opt-ins, repeat apply, backups and settings'
fi

cli plan --profile pop > "$sandbox/out"
grep -q 'Pop!_OS 24.04' "$sandbox/out"
grep -q 'via APT' "$sandbox/out"
if grep -Eq 'Fedora|GNOME|Remove if safe' "$sandbox/out"; then exit 1; fi
pop_config="$sandbox/pop-config"
pop_data="$sandbox/pop-data"
pop_backup="$sandbox/pop-backup"
mkdir -p "$pop_backup"
XDG_CONFIG_HOME="$pop_config" XDG_DATA_HOME="$pop_data" bash "$root/desktop/cosmic/apply.sh" "$pop_backup"
keyboard="$pop_config/cosmic/com.system76.CosmicComp/v1/xkb_config"
theme="$pop_config/cosmic/com.system76.CosmicTheme.Mode/v1/is_dark"
grep -Fq 'layout: "de"' "$keyboard"
cmp "$root/assets/wallpapers/wallpaper.jpg" "$pop_data/backgrounds/linux-setup.jpg"
printf '%s\n' '(layout: "us")' > "$keyboard"
printf '%s\n' false > "$theme"
XDG_CONFIG_HOME="$pop_config" XDG_DATA_HOME="$pop_data" bash "$root/desktop/cosmic/apply.sh" "$pop_backup"
grep -Fxq '(layout: "us")' "$keyboard"
grep -Fxq true "$theme"
grep -Fxq false "$pop_backup/$theme"
echo 'ok - Pop!_OS plan and COSMIC configuration preservation'

# Check the OS-specific package settings and both Flatpak service scopes.
source "$root/lib/modules/laptop-updates.sh"
fedora_policy="$(laptop_update_policy fedora)"
pop_policy="$(laptop_update_policy pop)"
grep -Fxq 'apply_updates = yes' <<< "$fedora_policy"
grep -Fxq 'reboot = never' <<< "$fedora_policy"
grep -Fxq 'Unattended-Upgrade::Origins-Pattern:: "origin=*";' <<< "$pop_policy"
grep -Fxq 'Unattended-Upgrade::Automatic-Reboot "false";' <<< "$pop_policy"
for scope in system user; do
  flatpak_update_service "$scope" > "$sandbox/linux-setup-flatpak-update.service"
  grep -Fxq "ExecStart=/usr/bin/flatpak update --$scope --noninteractive -y" "$sandbox/linux-setup-flatpak-update.service"
  flatpak_update_timer > "$sandbox/linux-setup-flatpak-update.timer"
  grep -Fxq 'Persistent=true' "$sandbox/linux-setup-flatpak-update.timer"
  if [[ -x /usr/bin/flatpak ]] && command -v systemd-analyze >/dev/null; then
    systemd-analyze verify "$sandbox/linux-setup-flatpak-update.service" "$sandbox/linux-setup-flatpak-update.timer"
  fi
done
if [[ $(id -u) != 0 && -f /etc/fedora-release ]] && command -v fish >/dev/null; then
  grep -Fq 'sudo dnf install -y dnf5-plugin-automatic flatpak' "$sandbox/log"
  grep -Fq 'sudo systemctl enable --now dnf5-automatic.timer linux-setup-flatpak-update.timer' "$sandbox/log"
  grep -Fq 'systemctl --user enable --now linux-setup-flatpak-update.timer' "$sandbox/log"
fi
echo 'ok - laptop update policies, timer units and Fedora installation wiring'

# A maintenance preview may run from Fedora. It must leave the saved profile and SSH alone.
cli server maintenance --dry-run --auto-reboot > "$sandbox/out"
grep -Fq 'Automatic kernel reboot: true' "$sandbox/out"
if grep -Eiq 'reconnect|firewall|SSHD' "$sandbox/out"; then exit 1; fi
cli cache run printenv UV_CACHE_DIR > "$sandbox/out"
grep -Fxq "$sandbox/home/.cache/linux-setup/dependencies/uv" "$sandbox/out"
env PIP_CACHE_DIR=/tmp/agent-pip "$root/linux-setup" cache run printenv PIP_CACHE_DIR > "$sandbox/out"
grep -Fxq /tmp/agent-pip "$sandbox/out"
echo 'ok - server maintenance preview and reusable dependency cache environment'
