#!/usr/bin/env bash
mapfile -t removals < <(fedora_dev_config_list laptop remove)
for package in "${removals[@]}"; do
  related=()
  if [[ $package == libreoffice-writer ]] && rpm -q --quiet libreoffice-writer; then
    mapfile -t related < <(fedora_dev_config_list laptop writer_dependencies)
  fi
  remove_reviewed "$package" "${related[@]}" || warn "Kept $package for review"
done
# Fedora may depend on Firefox for its Workstation identity.
remove_reviewed firefox firefox-langpacks || warn 'Keeping Firefox and Fedora Workstation identity'
