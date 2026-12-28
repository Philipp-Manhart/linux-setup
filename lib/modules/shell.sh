#!/usr/bin/env bash
log "Installing JetBrainsMono Nerd Font and configuring Fish + Starship"
FONT_DIR="$XDG_DATA_HOME/fonts/JetBrainsMonoNerdFont"
if ! fc-match 'JetBrainsMono Nerd Font' 2>/dev/null | grep -i 'JetBrainsMono Nerd Font' >/dev/null; then
  tmp_font_dir="$(mktemp -d)"
  curl -fL --retry 3 \
    https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.tar.xz \
    -o "$tmp_font_dir/JetBrainsMono.tar.xz"
  mkdir -p "$FONT_DIR"
  tar -xf "$tmp_font_dir/JetBrainsMono.tar.xz" -C "$FONT_DIR"
  rm -rf "$tmp_font_dir"
  fc-cache -f >/dev/null
fi

cat > "$XDG_CONFIG_HOME/starship.toml" <<'EOF'
# managed-by-linux-setup
# One-line prompt: blue Powerline directory capsule, compact Git/project context,
# real directory names (no path-to-icon substitutions), and a blue prompt arrow.

format = "$directory$git_branch$git_status$python$nodejs$bun$golang$cmd_duration$character"
add_newline = false

[directory]
style = "bold fg:#ffffff bg:#769ff0"
format = "[](fg:#769ff0)[ $path ]($style)[](fg:#769ff0) "
truncation_length = 5
truncation_symbol = "…/"
read_only = " read-only"

[git_branch]
symbol = ""
style = "bold #769ff0"
format = "[$branch]($style) "

[git_status]
style = "bold yellow"
format = "([$all_status$ahead_behind]($style) )"
conflicted = "=${count}"
ahead = "⇡${count}"
behind = "⇣${count}"
diverged = "⇕⇡${ahead_count}⇣${behind_count}"
up_to_date = ""
untracked = "?${count}"
stashed = "*${count}"
modified = "!${count}"
staged = "+${count}"
renamed = "»${count}"
deleted = "✘${count}"

[python]
symbol = "Python "
style = "bold yellow"
version_format = "${major}.${minor}"
format = "[$symbol$version]($style) "

[nodejs]
symbol = "Node "
style = "bold green"
version_format = "${major}.${minor}"
format = "[$symbol$version]($style) "

[bun]
symbol = "Bun "
style = "bold yellow"
version_format = "${major}.${minor}"
format = "[$symbol$version]($style) "

[golang]
symbol = "Go "
style = "bold cyan"
version_format = "${major}.${minor}"
format = "[$symbol$version]($style) "

[cmd_duration]
min_time = 1500
style = "dimmed white"
format = "[took $duration]($style) "

[character]
success_symbol = "[❯](bold #769ff0)"
error_symbol = "[❯](bold #769ff0)"
vimcmd_symbol = "[❮](bold #769ff0)"
EOF

# Fish gets a native XDG environment file; no ~/.bashrc or ~/.bash_profile is needed.
cat > "$XDG_CONFIG_HOME/fish/conf.d/10-dev-machine.fish" <<'EOF'
# managed-by-linux-setup
set -gx XDG_CONFIG_HOME "$HOME/.config"
set -gx XDG_DATA_HOME "$HOME/.local/share"
set -gx XDG_STATE_HOME "$HOME/.local/state"
set -gx XDG_CACHE_HOME "$HOME/.cache"
set -gx XDG_BIN_HOME "$HOME/.local/bin"
set -gx DEV_HOME "$HOME/Code"

set -gx CODEX_HOME "$XDG_DATA_HOME/codex"
set -gx DOCKER_CONFIG "$XDG_CONFIG_HOME/docker"
set -gx STARSHIP_CONFIG "$XDG_CONFIG_HOME/starship.toml"

set -gx GOPATH "$XDG_DATA_HOME/go"
set -gx GOBIN "$XDG_BIN_HOME"
set -gx GOMODCACHE "$XDG_CACHE_HOME/go/mod"
set -gx GOCACHE "$XDG_CACHE_HOME/go/build"

set -gx RUSTUP_HOME "$XDG_DATA_HOME/rustup"
set -gx CARGO_HOME "$XDG_DATA_HOME/cargo"

set -gx NPM_CONFIG_USERCONFIG "$XDG_CONFIG_HOME/npm/npmrc"
set -gx NPM_CONFIG_CACHE "$XDG_CACHE_HOME/npm"
set -gx NPM_CONFIG_PREFIX "$XDG_DATA_HOME/npm"
set -gx PNPM_HOME "$XDG_DATA_HOME/pnpm"

set -gx BUN_INSTALL_CACHE_DIR "$XDG_CACHE_HOME/bun/install"
set -gx BUN_INSTALL_GLOBAL_DIR "$XDG_DATA_HOME/bun/install/global"
set -gx BUN_INSTALL_BIN "$XDG_BIN_HOME"
set -gx BUN_RUNTIME_TRANSPILER_CACHE_PATH "$XDG_CACHE_HOME/bun/runtime"

set -q UV_CACHE_DIR; or set -gx UV_CACHE_DIR "$XDG_CACHE_HOME/linux-setup/dependencies/uv"
set -q PIP_CACHE_DIR; or set -gx PIP_CACHE_DIR "$XDG_CACHE_HOME/linux-setup/dependencies/pip"

set -gx PYTHON_HISTORY "$XDG_STATE_HOME/python/history"
set -gx NODE_REPL_HISTORY "$XDG_STATE_HOME/node/repl_history"
set -gx LESSHISTFILE "$XDG_STATE_HOME/less/history"

fish_add_path -g "$XDG_BIN_HOME" "$XDG_DATA_HOME/mise/shims" "$XDG_DATA_HOME/cargo/bin" "$XDG_DATA_HOME/pnpm" "$XDG_DATA_HOME/npm/bin"
EOF

cat > "$XDG_CONFIG_HOME/fish/conf.d/20-linux-setup.fish" <<'EOF'
# managed-by-linux-setup

# Start directly at the prompt; suppress Fish's default welcome message.
set -g fish_greeting ""

if status is-interactive
    # mise owns tool versions and project environments.
    if type -q mise
        mise activate fish | source
    end

    # Fast, context-aware prompt.
    if type -q starship
        starship init fish | source
    end

    # Smarter navigation without replacing normal `cd`.
    if type -q zoxide
        zoxide init fish | source
    end

    # Small set of quality-of-life abbreviations.
    abbr --add cls clear
    abbr --add c 'code .'
    abbr --add ll 'ls -lah --color=auto'
    abbr --add la 'ls -A --color=auto'
    abbr --add g git
    abbr --add ga 'git add'
    abbr --add gs 'git status'
    abbr --add gl 'git log --oneline --graph --decorate --all'
    abbr --add gp 'git push'
    abbr --add gc 'git commit'
end
EOF

cat > "$XDG_CONFIG_HOME/fish/functions/mkcd.fish" <<'EOF'
# managed-by-linux-setup
function mkcd --description 'Create a directory and enter it'
    mkdir -p -- $argv[1]; and cd -- $argv[1]
end
EOF

cat > "$XDG_CONFIG_HOME/fish/functions/code-web.fish" <<'EOF'
# managed-by-linux-setup
function code-web --description 'Open VS Code with the Web Development profile'
    if test (count $argv) -eq 0
        command code --profile "Web Development" .
    else
        command code --profile "Web Development" $argv
    end
end
EOF

cat > "$XDG_CONFIG_HOME/fish/functions/code-data.fish" <<'EOF'
# managed-by-linux-setup
function code-data --description 'Open VS Code with the Python & Data profile'
    if test (count $argv) -eq 0
        command code --profile "Python & Data" .
    else
        command code --profile "Python & Data" $argv
    end
end
EOF

# Validate every generated Fish file before making Fish the login shell.
for fish_file in \
  "$XDG_CONFIG_HOME/fish/conf.d/10-dev-machine.fish" \
  "$XDG_CONFIG_HOME/fish/conf.d/20-linux-setup.fish" \
  "$XDG_CONFIG_HOME/fish/functions/mkcd.fish" \
  "$XDG_CONFIG_HOME/fish/functions/code-web.fish" \
  "$XDG_CONFIG_HOME/fish/functions/code-data.fish"; do
  fish -n "$fish_file" || die "Generated invalid Fish configuration: $fish_file"
done

FISH_BIN="$(command -v fish)"
CURRENT_SHELL="$(getent passwd "$(id -un)" | cut -d: -f7)"
if [[ "$CURRENT_SHELL" != "$FISH_BIN" ]]; then
  sudo usermod --shell "$FISH_BIN" "$(id -un)"
fi
ok "Fish configured as the default login shell; Starship, mise and zoxide are Fish-native"
