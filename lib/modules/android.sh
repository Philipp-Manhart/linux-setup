#!/usr/bin/env bash
if [[ $profile == pop ]]; then
  sudo apt-get install -y openjdk-21-jdk adb
else
  sudo dnf install -y java-25-openjdk-devel android-tools
fi
sdk="${ANDROID_HOME:-$HOME/Android/Sdk}"
manager="$sdk/cmdline-tools/latest/bin/sdkmanager"
if [[ ! -x "$manager" ]]; then
  [[ ! -e "$sdk/cmdline-tools/latest" ]] || die "Review existing SDK at $sdk"
  curl -fsSL https://dl.google.com/android/repository/commandlinetools-linux-17093898_latest.zip -o "$work/sdk.zip"
  echo "004febf4fc1c08a429c3a8bb9811ce5b48c69652  $work/sdk.zip" | sha1sum -c -
  unzip -q "$work/sdk.zip" -d "$work"
  mkdir -p "$sdk/cmdline-tools"
  mv "$work/cmdline-tools" "$sdk/cmdline-tools/latest"
fi
"$manager" --sdk_root="$sdk" 'platform-tools' 'platforms;android-36' 'build-tools;36.0.0'
preserve_file "$XDG_CONFIG_HOME/fish/conf.d/30-android.fish"
printf 'set -gx ANDROID_HOME %s\nfish_add_path "$ANDROID_HOME/platform-tools" "$ANDROID_HOME/cmdline-tools/latest/bin"\n' "$(fish -c 'string escape -- $argv[1]' "$sdk")" > "$XDG_CONFIG_HOME/fish/conf.d/30-android.fish"
