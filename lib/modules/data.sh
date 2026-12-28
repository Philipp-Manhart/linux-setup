#!/usr/bin/env bash
mise use -g "uv@$UV_VERSION"
mise reshim
if [[ $PYTHON_VERSION == latest ]]; then
  PYTHON_VERSION="$(uv python list --only-downloads --all-versions --output-format json |
    jq -er '[.[] | select(.implementation=="cpython" and .variant=="default" and (.version|test("^3[.][0-9]+[.][0-9]+$")))][0].version')"
fi
uv python install "$PYTHON_VERSION" --default
uv python pin --global "$PYTHON_VERSION"
