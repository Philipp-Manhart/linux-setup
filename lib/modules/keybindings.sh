#!/usr/bin/env bash
# Keyboard shortcuts are profile resources, unlike application-wide settings.
# Write the same managed map to Default and every named profile, preserving
# unrelated user bindings. Scan-code bindings keep the shortcuts physical and
# therefore predictable on a German keyboard layout.
log "Applying shared VS Code keyboard shortcuts to all profiles"
keybindings_tmp="$(mktemp)"
cat > "$keybindings_tmp" <<'EOF'
[
  {
    "key": "ctrl+[Backquote]",
    "command": "workbench.action.splitEditor"
  },
  {
    "key": "ctrl+d",
    "command": "editor.action.copyLinesDownAction",
    "when": "editorTextFocus && !editorReadonly"
  },
  {
    "key": "ctrl+shift+alt+down",
    "command": "-editor.action.copyLinesDownAction",
    "when": "editorTextFocus && !editorReadonly"
  },
  {
    "key": "ctrl+[Backslash]",
    "command": "editor.action.commentLine",
    "when": "editorTextFocus && !editorReadonly"
  },
  {
    "key": "ctrl+shift+7",
    "command": "-editor.action.commentLine",
    "when": "editorTextFocus && !editorReadonly"
  },
  {
    "key": "ctrl+t",
    "command": "-workbench.action.showAllSymbols"
  },
  {
    "key": "ctrl+t",
    "command": "workbench.action.terminal.toggleTerminal"
  },
  {
    "key": "ctrl+shift+[Equal]",
    "command": "-workbench.action.terminal.toggleTerminal"
  },
  {
    "key": "ctrl+shift+t",
    "command": "-workbench.action.reopenClosedEditor"
  },
  {
    "key": "ctrl+shift+t",
    "command": "workbench.action.terminal.new"
  },
  {
    "key": "ctrl+f",
    "command": "-workbench.action.terminal.focusFind",
    "when": "terminalFocus"
  }
]
EOF

if ! jq empty "$keybindings_tmp" >/dev/null 2>&1; then
  rm -f "$keybindings_tmp"
  die "The installer generated invalid VS Code keybindings JSON."
fi

merge_keybindings() {
  local keybindings_file="$1" merged_file normalized_file
  mkdir -p "$(dirname -- "$keybindings_file")"
  merged_file="$(mktemp)"
  if [[ -s "$keybindings_file" ]]; then
    normalized_file="$(mktemp)"
    # VS Code creates JSONC keybindings files with a leading comment. Support
    # that normal form before merging; fail clearly for more complex invalid JSONC.
    sed -E '/^[[:space:]]*\/\//d; /^[[:space:]]*\/\*/,/\*\//d' "$keybindings_file" > "$normalized_file"
    if jq empty "$normalized_file" >/dev/null 2>&1 && jq -s '
      .[0] as $old | .[1] as $managed |
      ($managed | map(.key) | unique) as $managed_keys |
      (($old | map(select(.key as $key | ($managed_keys | index($key) | not)))) + $managed)
    ' "$normalized_file" "$keybindings_tmp" > "$merged_file"; then
      mv "$merged_file" "$keybindings_file"
    else
      rm -f "$normalized_file" "$merged_file"
      die "Existing VS Code keybindings are not valid JSON or simple JSONC: $keybindings_file"
    fi
    rm -f "$normalized_file"
  else
    cp -- "$keybindings_tmp" "$keybindings_file"
    rm -f "$merged_file"
  fi
}

merge_keybindings "$VSCODE_USER_DIR/keybindings.json"
for profile_name in "$VSCODE_WEB_PROFILE" "$VSCODE_DATA_PROFILE"; do
  if profile_file="$(profile_settings_path "$profile_name")"; then
    merge_keybindings "$(dirname -- "$profile_file")/keybindings.json"
  else
    warn "Could not locate VS Code profile metadata for '$profile_name'; keybindings were not changed."
  fi
done
rm -f "$keybindings_tmp"
ok "VS Code keyboard shortcuts shared across Default, Web Development and Python & Data"
