#!/usr/bin/env bash
readonly VSCODE_WEB_PROFILE="$(fedora_dev_config_value vscode web_profile 'Web Development')"
readonly VSCODE_DATA_PROFILE="$(fedora_dev_config_value vscode data_profile 'Python & Data')"
readonly NODE_VERSION="$(fedora_dev_config_value toolchain node latest)"
readonly PNPM_VERSION="$(fedora_dev_config_value toolchain pnpm latest)"
readonly BUN_VERSION="$(fedora_dev_config_value toolchain bun latest)"
readonly GO_VERSION="$(fedora_dev_config_value toolchain go latest)"
readonly RUST_VERSION="$(fedora_dev_config_value toolchain rust stable)"
readonly UV_VERSION="$(fedora_dev_config_value toolchain uv latest)"
PYTHON_VERSION="$(fedora_dev_config_value toolchain python latest)"

mkdir -p \
  "$XDG_CONFIG_HOME" \
  "$XDG_DATA_HOME" \
  "$XDG_STATE_HOME" \
  "$XDG_CACHE_HOME" \
  "$XDG_BIN_HOME" \
  "$DEV_HOME"

log "Preparing the clean XDG home layout"

mkdir -p \
  "$XDG_CONFIG_HOME/fish/conf.d" \
  "$XDG_CONFIG_HOME/fish/functions" \
  "$XDG_CONFIG_HOME/environment.d" \
  "$XDG_CONFIG_HOME/npm" \
  "$XDG_CONFIG_HOME/docker" \
  "$XDG_CONFIG_HOME/git" \
  "$XDG_DATA_HOME/go" \
  "$XDG_DATA_HOME/cargo" \
  "$XDG_DATA_HOME/rustup" \
  "$XDG_DATA_HOME/npm" \
  "$XDG_DATA_HOME/pnpm" \
  "$XDG_DATA_HOME/bun/install/global" \
  "$XDG_CACHE_HOME/go/build" \
  "$XDG_CACHE_HOME/go/mod" \
  "$XDG_CACHE_HOME/npm" \
  "$XDG_CACHE_HOME/bun/install" \
  "$XDG_CACHE_HOME/bun/runtime" \
  "$XDG_STATE_HOME/python" \
  "$XDG_STATE_HOME/node" \
  "$XDG_STATE_HOME/less" \
  "$XDG_CONFIG_HOME/dev-machine"
# Keep future CLI state out of $HOME.
cat > "$XDG_CONFIG_HOME/environment.d/10-dev-machine.conf" <<EOF
# managed-by-linux-setup
XDG_CONFIG_HOME=$XDG_CONFIG_HOME
XDG_DATA_HOME=$XDG_DATA_HOME
XDG_STATE_HOME=$XDG_STATE_HOME
XDG_CACHE_HOME=$XDG_CACHE_HOME
XDG_BIN_HOME=$XDG_BIN_HOME
DEV_HOME=$DEV_HOME

# Runtime/tool state
CODEX_HOME=$XDG_DATA_HOME/codex
DOCKER_CONFIG=$XDG_CONFIG_HOME/docker
STARSHIP_CONFIG=$XDG_CONFIG_HOME/starship.toml

# Go: no visible ~/go directory
GOPATH=$XDG_DATA_HOME/go
GOBIN=$XDG_BIN_HOME
GOMODCACHE=$XDG_CACHE_HOME/go/mod
GOCACHE=$XDG_CACHE_HOME/go/build

# Rust: mise uses rustup internally; keep its toolchains and Cargo installs XDG-clean.
RUSTUP_HOME=$XDG_DATA_HOME/rustup
CARGO_HOME=$XDG_DATA_HOME/cargo

# npm/pnpm: no ~/.npm cache or ad-hoc global package folder
NPM_CONFIG_USERCONFIG=$XDG_CONFIG_HOME/npm/npmrc
NPM_CONFIG_CACHE=$XDG_CACHE_HOME/npm
NPM_CONFIG_PREFIX=$XDG_DATA_HOME/npm
PNPM_HOME=$XDG_DATA_HOME/pnpm

# Bun: mise owns the binary; XDG owns package/cache state
BUN_INSTALL_CACHE_DIR=$XDG_CACHE_HOME/bun/install
BUN_INSTALL_GLOBAL_DIR=$XDG_DATA_HOME/bun/install/global
BUN_INSTALL_BIN=$XDG_BIN_HOME
BUN_RUNTIME_TRANSPILER_CACHE_PATH=$XDG_CACHE_HOME/bun/runtime

# Reuse downloaded Python dependencies across projects and worktrees.
UV_CACHE_DIR=${UV_CACHE_DIR:-$XDG_CACHE_HOME/linux-setup/dependencies/uv}
PIP_CACHE_DIR=${PIP_CACHE_DIR:-$XDG_CACHE_HOME/linux-setup/dependencies/pip}

# Histories/state
PYTHON_HISTORY=$XDG_STATE_HOME/python/history
NODE_REPL_HISTORY=$XDG_STATE_HOME/node/repl_history
LESSHISTFILE=$XDG_STATE_HOME/less/history

# GUI apps and shells can resolve user binaries and mise tools.
PATH=$XDG_BIN_HOME:$XDG_DATA_HOME/mise/shims:$XDG_DATA_HOME/cargo/bin:$XDG_DATA_HOME/pnpm:$XDG_DATA_HOME/npm/bin:\${PATH}
EOF

# Apply the same environment immediately to this bootstrap process.
set -a
# shellcheck disable=SC1090
source "$XDG_CONFIG_HOME/environment.d/10-dev-machine.conf"
set +a
export PATH
