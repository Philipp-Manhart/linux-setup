#!/usr/bin/env bash
mise use -g "node@$NODE_VERSION" "pnpm@$PNPM_VERSION" "bun@$BUN_VERSION"
mise reshim
npm install -g typescript@latest
