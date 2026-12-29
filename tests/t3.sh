#!/usr/bin/env bash
set -Eeuo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME=$tmp PATH="$tmp/bin:/usr/bin" XDG_STATE_HOME="$tmp/state"
unset T3CODE_HOME T3CODE_INSTALL_BIN_DIR
mkdir -p "$tmp/bin" "$tmp/.t3/bin" "$tmp/.t3/userdata"
cat > "$tmp/bin/stub" <<'STUB'
#!/usr/bin/env bash
echo "${0##*/} $*" >> "$HOME/log"
case "${0##*/} $*" in
  'loginctl show-user '*) echo yes ;;
  't3 status --json') echo '{"service":{"installed":true},"connect":{"enabled":true}}' ;;
  't3 connect status') exit "${TUNNEL_ERROR:-0}" ;;
  'systemctl --user is-'*|'tailscale serve status'|'t3 --version') ;;
  *) exit 55 ;;
esac
STUB
chmod +x "$tmp/bin/stub"
for cmd in sudo curl tailscale loginctl systemctl; do ln -s stub "$tmp/bin/$cmd"; done
ln -s "$tmp/bin/stub" "$tmp/.t3/bin/t3"
for profile in laptop pop server; do
  ./linux-setup plan --profile "$profile" > "$tmp/plan"
  if grep -q 'T3 Code' "$tmp/plan"; then exit 1; fi
  case $profile in
    laptop) answers=7 ;;
    pop) answers=6 ;;
    server) answers=1 ;;
  esac
  { for ((i=0;i<answers;i++)); do echo n; done; echo y; } |
    ./linux-setup plan --profile "$profile" --interactive > "$tmp/plan"
  grep -q 'T3 Code' "$tmp/plan"
done
[[ ! -e $tmp/log && ! -e $tmp/state ]]
mkdir -p "$tmp/state/linux-setup"
echo t3_host=true > "$tmp/state/linux-setup/server-options"
./linux-setup plan --profile server > "$tmp/plan"
grep -q 'T3 Code' "$tmp/plan"
./linux-setup plan --profile server --defaults > "$tmp/plan"
if grep -q 'T3 Code' "$tmp/plan"; then exit 1; fi
if (( EUID != 0 )); then
  ./linux-setup t3 setup
  ./linux-setup t3 setup
  if grep -Eq '^sudo|^curl|^t3 (up|pair)|^systemctl --user (start|enable)' "$tmp/log"; then exit 1; fi
fi
./linux-setup t3 status
if TUNNEL_ERROR=1 ./linux-setup t3 status; then exit 1; fi
echo '{"serviceManaged":false}' > "$tmp/.t3/userdata/server-runtime.json"
if ./linux-setup t3 status; then exit 1; fi
if ./linux-setup t3 pair > "$tmp/output" 2>&1; then exit 1; fi
echo 'ok - T3 profile choices, repeat setup, service ownership and pairing privacy'

# Use a private pseudo-terminal so prompts and QR output stay in the sandbox.
if (( EUID != 0 )); then
  rm "$tmp/.t3/userdata/server-runtime.json"
  cat > "$tmp/bin/first" <<'STUB'
#!/usr/bin/env bash
echo "${0##*/} $*" >> "$HOME/log"
case "${0##*/} $*" in
  'loginctl show-user '*) echo no ;;
  't3 status --json') echo '{"service":{"installed":false},"connect":{"enabled":false}}' ;;
  't3 up --connect'|'sudo loginctl enable-linger '*|'tailscale serve status'|'tailscale ip -4'|'t3 pair --tailscale'|'t3 connect status'|'t3 --version'|'systemctl --user is-'*) ;;
  *) exit 55 ;;
esac
STUB
  chmod +x "$tmp/bin/first"
  mv "$tmp/bin/first" "$tmp/bin/stub"
  python3 - <<'PY'
import os, pty, subprocess
for action, answer in [('setup', ''), ('pair', 'n'), ('pair', 'y')]:
    master, slave = pty.openpty()
    try:
        os.write(master, (answer + '\n').encode())
        subprocess.run(['./linux-setup', 't3', action], stdin=slave, stdout=slave,
                       stderr=slave, timeout=10, check=True)
    finally:
        os.close(master)
        os.close(slave)
PY
  grep -q '^sudo loginctl enable-linger ' "$tmp/log"
  [[ $(grep -cx 't3 up --connect' "$tmp/log") == 1 ]]
  [[ $(grep -cx 't3 pair --tailscale' "$tmp/log") == 1 ]]
fi
