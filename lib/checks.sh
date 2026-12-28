#!/usr/bin/env bash
workstation_check() {
  local failed=0 tool package extension editor installed checkout skill target
  local -a args
  local VSCODE_WEB_PROFILE VSCODE_DATA_PROFILE
  local -a tools=(git git-lfs gh fish btop mise rustc starship zoxide)
  if has_module web; then tools+=(node pnpm bun tsc); fi
  if has_module data; then tools+=(uv python); fi
  if has_module go; then tools+=(go); fi
  if has_module apps || has_module pop_apps; then
    tools+=(code docker tailscale)
    for package in brave-origin docker-compose-plugin docker-buildx-plugin; do
      if has_module pop_apps; then
        [[ $(dpkg-query -W -f='${db:Status-Status}' "$package" 2>/dev/null) == installed ]] ||
          { echo "Missing package: $package"; failed=1; }
      else
        rpm -q "$package" || failed=1
      fi
    done
    for package in io.github.kolunmi.Bazaar org.localsend.localsend_app; do
      flatpak info "$package" >/dev/null || failed=1
    done
    local -a services=(docker tailscaled)
    if has_module apps; then services+=(firewalld); fi
    for tool in "${services[@]}"; do
      systemctl is-active --quiet "$tool" || { echo "Inactive: $tool"; failed=1; }
    done
    if has_module pop_apps; then
      for tool in x-scheme-handler/http x-scheme-handler/https; do
        [[ $(xdg-mime query default "$tool") == brave-origin.desktop ]] ||
          { echo "Brave Origin is not the default for $tool"; failed=1; }
      done
      local cosmic_dir="$XDG_CONFIG_HOME/cosmic"
      [[ $(cat "$cosmic_dir/com.system76.CosmicTheme.Mode/v1/is_dark" 2>/dev/null) == true ]] ||
        { echo 'COSMIC dark mode is not selected'; failed=1; }
      cmp -s "$CLI_DIR/assets/wallpapers/wallpaper.jpg" "$XDG_DATA_HOME/backgrounds/linux-setup.jpg" &&
        grep -Fq 'linux-setup.jpg' "$cosmic_dir/com.system76.CosmicBackground/v1/all" ||
        { echo 'COSMIC wallpaper is missing or changed'; failed=1; }
    else
      if rpm -q --quiet gnome-software; then echo 'GNOME Software still installed'; failed=1; fi
      [[ $(xdg-settings get default-web-browser) == brave-origin.desktop ]] || { echo 'Brave Origin is not default'; failed=1; }
      [[ $(gsettings get org.gnome.desktop.interface icon-theme) == "'WhiteSur-dark'" ]] || { echo 'WhiteSur-dark not selected'; failed=1; }
      for extension in blur-my-shell@aunetx nextpinp@leonid.nasedkin; do
        gnome-extensions list --enabled | grep -Fx "$extension" || { echo "Inactive: $extension"; failed=1; }
      done
      [[ $(getenforce) == Enforcing ]] || { echo 'SELinux is not enforcing'; failed=1; }
    fi
    if has_module docker_group && ! id -nG | tr ' ' '\n' | grep -Fx docker; then
      echo 'Missing Docker group membership'; failed=1
    fi
    VSCODE_WEB_PROFILE="$(fedora_dev_config_value vscode web_profile 'Web Development')"
    VSCODE_DATA_PROFILE="$(fedora_dev_config_value vscode data_profile 'Python & Data')"
    for editor in Default "$VSCODE_WEB_PROFILE" "$VSCODE_DATA_PROFILE"; do
      args=()
      [[ $editor == Default ]] || args=(--profile "$editor")
      installed="$(code --list-extensions "${args[@]}" 2>/dev/null || true)"
      while read -r extension; do
        grep -Fxiq "$extension" <<< "$installed" || { echo "Missing: $editor $extension"; failed=1; }
      done < <(editor_extensions "$editor")
    done
  fi
  if has_module codex; then
    tools+=(codex)
    checkout="$(fedora_dev_expand_path "$(fedora_dev_config_value skills checkout "$DEV_HOME/skills")")"
    local count=0
    while IFS= read -r -d '' skill; do
      target="$CODEX_SKILLS_DIR/$(basename "$(dirname "$skill")")"
      [[ -L $target && $target/SKILL.md -ef $skill ]] || { echo "Missing link: $target"; failed=1; }
      count=$((count + 1))
    done < <(find "$checkout" -type f -name SKILL.md -print0)
    (( count > 0 )) || { echo 'Missing Codex skills'; failed=1; }
  fi
  if has_module opencode; then tools+=(opencode); fi
  if has_module utilities; then
    tools+=(lazydocker)
    if has_module pop_apps; then
      for package in tree bat ripgrep fd-find fzf; do
        [[ $(dpkg-query -W -f='${db:Status-Status}' "$package" 2>/dev/null) == installed ]] ||
          { echo "Missing package: $package"; failed=1; }
      done
    else
      while read -r package; do rpm -q "$package" || failed=1; done < <(fedora_dev_config_list laptop extra_packages)
    fi
  fi
  if has_module android; then tools+=(adb sdkmanager); fi
  for tool in "${tools[@]}"; do
    command -v "$tool" || { echo "Missing: $tool"; failed=1; }
  done
  [[ $(fedora_dev_login_shell) == */fish ]] || { echo 'Expected Fish login shell'; failed=1; }
  return "$failed"
}
