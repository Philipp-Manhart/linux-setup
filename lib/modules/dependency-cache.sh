#!/usr/bin/env bash

run_with_dependency_cache() {
  [[ $# -gt 0 ]] || die 'Usage: linux-setup cache run COMMAND [ARG...]'
  local cache="$XDG_CACHE_HOME/linux-setup/dependencies"
  export UV_CACHE_DIR="${UV_CACHE_DIR:-$cache/uv}"
  export PIP_CACHE_DIR="${PIP_CACHE_DIR:-$cache/pip}"
  export NPM_CONFIG_CACHE="${npm_config_cache:-${NPM_CONFIG_CACHE:-$XDG_CACHE_HOME/npm}}"
  export GOCACHE="${GOCACHE:-$XDG_CACHE_HOME/go/build}"
  export GOMODCACHE="${GOMODCACHE:-$XDG_CACHE_HOME/go/mod}"
  export BUN_INSTALL_CACHE_DIR="${BUN_INSTALL_CACHE_DIR:-$XDG_CACHE_HOME/bun/install}"
  # pnpm and Cargo already share per-user stores by default. Keep their existing locations.
  exec "$@"
}
