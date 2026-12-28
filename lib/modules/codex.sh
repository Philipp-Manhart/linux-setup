#!/usr/bin/env bash
npm install -g @openai/codex@latest
checkout="$(fedora_dev_expand_path "$(fedora_dev_config_value skills checkout "$DEV_HOME/skills")")"
if [[ -d "$checkout" && ! -e "$checkout/.git" ]]; then
  warn 'Preserving local skills directory. Linking locally without pulling.'
  fedora_dev_skills_sync local
else
  fedora_dev_skills_sync
fi
