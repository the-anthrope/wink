#!/usr/bin/env bash
# Release builds for the stores.
#
#   tools/build_release.sh android [--bump]   Google Play bundle: build/war-within-us-release.aab
#   tools/build_release.sh windows            Steam, Windows:     build/windows/WarWithinUs.exe
#   tools/build_release.sh linux              Steam, Linux/Deck:  build/linux/WarWithinUs.x86_64
#   tools/build_release.sh all [--bump]       all three
#
# From PowerShell, at the repo root: bash tools/build_release.sh all
#
# Version name: application/config/version in game/project.godot, the one
# place it is kept (Settings shows it; the Android and Windows presets leave
# their own version fields empty so they take it from there).
# Android version code: tools/android_version_code. Google Play refuses an
# upload whose code is not higher than every earlier one, so pass --bump to
# add one to it before building (then commit the file).
#
# Android signing: the upload key made by tools/make_upload_key.sh, given
# in the environment, never in a file in the repo:
#   GODOT_ANDROID_KEYSTORE_RELEASE_PATH      the .jks file
#   GODOT_ANDROID_KEYSTORE_RELEASE_USER      the key alias
#   GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD  its password
# The Android build uses Gradle; the first run downloads Gradle and the
# Android libraries it needs (a few hundred MB, cached afterwards).
set -euo pipefail
source "$(dirname "$0")/env.sh"
require_godot

usage() {
  sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
}

target="${1:-}"
[ -n "$target" ] || usage
shift
bump=0
for a in "$@"; do
  case "$a" in
    --bump) bump=1 ;;
    *) echo "Unknown option: $a" >&2; usage ;;
  esac
done

presets="$GAME_DIR/export_presets.cfg"
code_file="$REPO_ROOT/tools/android_version_code"

version_name() {
  sed -n 's/^config\/version="\(.*\)"$/\1/p' "$GAME_DIR/project.godot" | head -n1
}

# Prints the value of option $2 in the preset named $1.
preset_option() {
  awk -v want="$1" -v key="$2" '
    /^\[preset\.[0-9]+\]$/ { sect = $0; gsub(/[\[\]]/, "", sect); opts = "" }
    /^\[preset\.[0-9]+\.options\]$/ { opts = $0; gsub(/[\[\]]/, "", opts) }
    /^name=/ && sect != "" && opts == "" { if ($0 == "name=\"" want "\"") hit = sect }
    opts != "" && opts == hit ".options" && index($0, key "=") == 1 { print substr($0, length(key) + 2); exit }
  ' "$presets"
}

# Sets option $2 to $3 in the preset named $1 (the option must exist).
set_preset_option() {
  local tmp="$presets.tmp"
  awk -v want="$1" -v key="$2" -v val="$3" '
    /^\[preset\.[0-9]+\]$/ { sect = $0; gsub(/[\[\]]/, "", sect); opts = "" }
    /^\[preset\.[0-9]+\.options\]$/ { opts = $0; gsub(/[\[\]]/, "", opts) }
    /^name=/ && sect != "" && opts == "" { if ($0 == "name=\"" want "\"") hit = sect }
    opts != "" && opts == hit ".options" && index($0, key "=") == 1 { print key "=" val; done = 1; next }
    { print }
    END { if (!done) exit 3 }
  ' "$presets" > "$tmp" || { rm -f "$tmp"; echo "Option $2 not found in preset \"$1\"." >&2; exit 1; }
  # Keep the file's line endings and only touch it when something changed.
  if cmp -s "$tmp" "$presets"; then rm -f "$tmp"; else mv "$tmp" "$presets"; fi
}

size_of() { du -h "$1" | cut -f1; }

# Godot reads the SDK and JDK locations from its editor settings, which
# live outside the project (the same step as tools/build_android.sh).
configure_android_sdk() {
  local java_home android_home settings
  java_home="${JAVA_HOME:-$(dirname "$(dirname "$(readlink -f "$(command -v java)")")")}"
  java_home="$(native_path "$java_home")"
  java_home="${java_home%/}"
  android_home="$(native_path "$ANDROID_HOME")"
  [ -d "$ANDROID_HOME/build-tools" ] || { echo "Android SDK missing. Run tools/setup_android.sh." >&2; exit 1; }
  settings="$GODOT_CONFIG_DIR/editor_settings-${GODOT_VERSION%.*}.tres"
  if [ ! -f "$settings" ]; then
    "$GODOT" --headless --path "$GAME_DIR" --import >/dev/null 2>&1 || true
  fi
  local key value
  for pair in "export/android/android_sdk_path=$android_home" "export/android/java_sdk_path=$java_home"; do
    key="${pair%%=*}"; value="${pair#*=}"
    if grep -q "^$key = " "$settings"; then
      sed -i "s|^$key = .*|$key = \"$value\"|" "$settings"
    else
      sed -i "/^\[resource\]/a $key = \"$value\"" "$settings"
    fi
  done
}

build_android() {
  local missing=() v
  for v in GODOT_ANDROID_KEYSTORE_RELEASE_PATH GODOT_ANDROID_KEYSTORE_RELEASE_USER GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD; do
    [ -n "${!v:-}" ] || missing+=("$v")
  done
  if [ "${#missing[@]}" -gt 0 ]; then
    {
      echo "Cannot sign the Android release: these environment variables are not set:"
      printf '  %s\n' "${missing[@]}"
      echo "Make the upload key once with tools/make_upload_key.sh, which prints the lines to set them."
    } >&2
    exit 1
  fi
  local keystore
  keystore="$(native_path "$GODOT_ANDROID_KEYSTORE_RELEASE_PATH")"
  [ -f "$keystore" ] || { echo "GODOT_ANDROID_KEYSTORE_RELEASE_PATH points at $keystore, which does not exist." >&2; exit 1; }
  case "$(printf '%s' "$keystore" | tr '[:upper:]' '[:lower:]')" in
    "$(printf '%s' "$REPO_ROOT/" | tr '[:upper:]' '[:lower:]')"*)
      echo "The release keystore is inside the repo ($keystore). Keep it outside, where it cannot be committed." >&2; exit 1 ;;
  esac
  export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$keystore"
  configure_android_sdk

  local code
  code="$(tr -d '[:space:]' < "$code_file")"
  [[ "$code" =~ ^[0-9]+$ ]] || { echo "$code_file must hold a whole number, not '$code'." >&2; exit 1; }
  if [ "$bump" = 1 ]; then
    code=$((code + 1))
    printf '%s\n' "$code" > "$code_file"
  fi
  set_preset_option "Android Release" "version/code" "$code"
  [ "$(preset_option "Android Release" "version/name")" = '""' ] \
    || echo "Note: the Android Release preset sets its own version/name; empty it to use project.godot's." >&2

  # The Gradle build template lives in game/android/ (ignored by git), so a
  # fresh checkout installs it on the first release build.
  local install=()
  if [ "$(cat "$GAME_DIR/android/.build_version" 2>/dev/null | tr -d '[:space:]')" != "${GODOT_VERSION}.stable" ]; then
    rm -rf "$GAME_DIR/android/build"
    install=(--install-android-build-template)
  fi

  # Godot reads Gradle's output until it ends, and a Gradle daemon left
  # running holds it open, so the export would never return: no daemon.
  export GRADLE_OPTS="${GRADLE_OPTS:+$GRADLE_OPTS }-Dorg.gradle.daemon=false"

  mkdir -p "$BUILD_DIR"
  local aab="$BUILD_DIR/war-within-us-release.aab"
  rm -f "$aab"
  echo "Android: version $(version_name) (code $code), arm64-v8a + armeabi-v7a, target SDK 36"
  "$GODOT" --headless --path "$GAME_DIR" "${install[@]}" --export-release "Android Release" "$aab"
  [ -f "$aab" ] || { echo "Export finished without producing $aab." >&2; exit 1; }
  if ! jarsigner -verify "$aab" 2>/dev/null | grep -q "jar verified"; then
    echo "$aab was built but is not signed." >&2
    exit 1
  fi
  echo "Wrote $aab ($(size_of "$aab")), signed"
}

build_desktop() {
  local preset="$1" dir="$2" file="$3"
  rm -rf "$dir"
  mkdir -p "$dir"
  echo "$preset: version $(version_name)"
  "$GODOT" --headless --path "$GAME_DIR" --export-release "$preset" "$dir/$file"
  [ -f "$dir/$file" ] || { echo "Export finished without producing $dir/$file." >&2; exit 1; }
  echo "Wrote $dir/$file ($(size_of "$dir/$file"))"
}

build_windows() { build_desktop "Windows Desktop" "$BUILD_DIR/windows" "WarWithinUs.exe"; }
build_linux() { build_desktop "Linux" "$BUILD_DIR/linux" "WarWithinUs.x86_64"; }

case "$target" in
  android) build_android ;;
  windows) build_windows ;;
  linux) build_linux ;;
  all) build_android; build_windows; build_linux ;;
  *) usage ;;
esac
