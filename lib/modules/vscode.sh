#!/usr/bin/env bash
if [[ $profile == pop ]]; then
  pop_install_code
else
  log "Installing Visual Studio Code from Microsoft's RPM repository"
  if [[ ! -f /etc/yum.repos.d/vscode.repo ]]; then
    sudo rpm --import https://packages.microsoft.com/keys/microsoft.asc
    printf '%s\n' \
      '[code]' \
      'name=Visual Studio Code' \
      'baseurl=https://packages.microsoft.com/yumrepos/vscode' \
      'enabled=1' \
      'autorefresh=1' \
      'type=rpm-md' \
      'gpgcheck=1' \
      'gpgkey=https://packages.microsoft.com/keys/microsoft.asc' \
      | sudo tee /etc/yum.repos.d/vscode.repo >/dev/null
  fi
  sudo dnf install -y code
fi
ok "Visual Studio Code installed"

ensure_code_profile() {
  local profile="$1"
  if code --list-extensions --profile "$profile" >/dev/null 2>&1; then
    return 0
  fi

  log "Creating VS Code profile: $profile"
  # VS Code creates a named profile when launched with --profile. There is no
  # separate non-GUI create-profile CLI, so a window may briefly/open during
  # the first bootstrap. Extension installation becomes fully scriptable after
  # the profile exists.
  code --profile "$profile" --new-window >/dev/null 2>&1 &

  local attempt
  for attempt in {1..20}; do
    if code --list-extensions --profile "$profile" >/dev/null 2>&1; then
      ok "VS Code profile created: $profile"
      return 0
    fi
    sleep 1
  done

  die "VS Code profile '$profile' could not be created automatically. Launch 'code --profile \"$profile\"' once, then rerun this installer."
}

log "Creating focused VS Code profiles"
ensure_code_profile "$VSCODE_WEB_PROFILE"
ensure_code_profile "$VSCODE_DATA_PROFILE"


for editor in Default "$VSCODE_WEB_PROFILE" "$VSCODE_DATA_PROFILE"; do
  args=()
  [[ $editor == Default ]] || args=(--profile "$editor")
  mapfile -t extensions < <(editor_extensions "$editor")
  installed="$(code --list-extensions "${args[@]}")"
  for extension in "${extensions[@]}"; do
    grep -Fxiq "$extension" <<< "$installed" && continue
    if [[ $extension == philipp-manhart.datsumi ]]; then
      extension="$work/datsumi.vsix"
      if [[ ! -s $extension ]]; then
        curl -fLsS https://github.com/Philipp-Manhart/datsumi/releases/download/v0.1.4/datsumi-0.1.4.vsix -o "$extension"
        echo "6f49e5e303d8c7b95dc825a1d12f88d768159be2fef0566c22d81a5a2e49badd  $extension" | sha256sum -c -
      fi
    fi
    code --install-extension "$extension" "${args[@]}"
  done
done
source "$CLI_DIR/lib/modules/editor-settings.sh"
source "$CLI_DIR/lib/modules/keybindings.sh"
