#!/usr/bin/env bash
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
for app in io.github.kolunmi.Bazaar org.localsend.localsend_app; do
  flatpak info "$app" >/dev/null 2>&1 || flatpak install --user -y flathub "$app"
  flatpak info "$app" >/dev/null
done
for mime in x-scheme-handler/{appstream,flatpak,flatpak+https} application/vnd.flatpak{,.ref} application/x-freedesktop-appstream-component; do
  xdg-mime default io.github.kolunmi.Bazaar.desktop "$mime"
done
