#!/usr/bin/env bash
if [[ $profile == pop ]]; then
  sudo apt-get update
  sudo apt-get install -y git git-lfs gh curl unzip zip tar xz-utils jq fish fontconfig btop
else
  sudo dnf install -y dnf5-plugins git git-lfs gh curl wget unzip zip tar xz jq fish fontconfig btop
fi
git lfs install --skip-repo
# Git defaults in XDG config (do not touch identity or existing ~/.gitconfig)
# -----------------------------------------------------------------------------
log "Writing conservative Git defaults"
GIT_XDG_CONFIG="$XDG_CONFIG_HOME/git/config"
if [[ ! -f "$GIT_XDG_CONFIG" ]]; then
  cat > "$GIT_XDG_CONFIG" <<'EOF'
# managed-by-linux-setup
[init]
    defaultBranch = main
[fetch]
    prune = true
[push]
    autoSetupRemote = true
[rerere]
    enabled = true
EOF
fi

cat > "$XDG_CONFIG_HOME/git/ignore" <<'EOF'
# managed-by-linux-setup
.DS_Store
Thumbs.db
*.swp
*~
EOF

log "Installing mise and the managed development toolchain"
if ! command_exists mise; then
  tmp_mise="$(mktemp)"
  curl -fsSL https://mise.run -o "$tmp_mise"
  sh "$tmp_mise"
  rm -f "$tmp_mise"
fi
export PATH="$XDG_BIN_HOME:$PATH"
command_exists mise || die "mise was installed but is not available on PATH."

mise use -g "rust@$RUST_VERSION" starship@latest zoxide@latest
mise reshim

# Keep the user's existing shortcuts working after migration from 0.1.
for helper in linux-setup dev-doctor dev-update; do
  target="$XDG_BIN_HOME/$helper"
  preserve_file "$target"
  case "$helper" in
    linux-setup) subcommand='' ;;
    dev-doctor) subcommand=doctor ;;
    dev-update) subcommand=update ;;
  esac
  printf '#!/usr/bin/env bash\nexec %q %s "$@"\n' "$CLI_DIR/linux-setup" "$subcommand" > "$work/$helper"
  install -m 755 "$work/$helper" "$target"
done
