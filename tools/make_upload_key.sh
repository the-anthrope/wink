#!/usr/bin/env bash
# Makes the Google Play upload key, once:
#
#   tools/make_upload_key.sh PATH.jks [ALIAS]
#
# From PowerShell, at the repo root, for example:
#   bash tools/make_upload_key.sh "$env:USERPROFILE/keys/war-within-us-upload.jks"
#
# PATH must be outside this repo (the key must never be committed). ALIAS
# defaults to "upload". It asks for a password (at least 6 characters) and
# the name to put on the certificate, makes a 4096-bit RSA key valid for
# 30 years in a PKCS12 keystore (one password for store and key, which is
# what Godot passes to Gradle), then prints the environment variable lines
# that tools/build_release.sh needs.
#
# With Play App Signing (the default for new apps), Google keeps the key
# that signs what players download; this one only proves uploads come from
# you. If it is lost, Play support can reset it, but that takes days: keep
# the file and its password backed up somewhere safe, apart from each other.
set -euo pipefail
source "$(dirname "$0")/env.sh"

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
  sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
fi
command -v keytool >/dev/null || { echo "keytool not found: install a JDK (17) and put its bin folder on PATH." >&2; exit 1; }

alias_name="${2:-upload}"
target="$(native_path "$(realpath -m "$1")")"
case "$target" in
  *.jks|*.keystore|*.p12) ;;
  *) echo "Give the key file a .jks name, e.g. war-within-us-upload.jks." >&2; exit 1 ;;
esac
repo_lower="$(printf '%s' "$REPO_ROOT/" | tr '[:upper:]' '[:lower:]')"
target_lower="$(printf '%s' "$target" | tr '[:upper:]' '[:lower:]')"
case "$target_lower" in
  "$repo_lower"*) echo "Refusing: $target is inside the repo. Choose a folder outside it, e.g. your user folder." >&2; exit 1 ;;
esac
[ ! -e "$target" ] || { echo "Refusing: $target already exists. An upload key is made once; move it away first if you really mean to replace it." >&2; exit 1; }
mkdir -p "$(dirname "$target")"

read -r -s -p "Password for the new key (at least 6 characters): " pw1; echo
read -r -s -p "Same password again: " pw2; echo
[ "$pw1" = "$pw2" ] || { echo "The passwords differ." >&2; exit 1; }
[ "${#pw1}" -ge 6 ] || { echo "The password must have at least 6 characters." >&2; exit 1; }
read -r -p "Name on the certificate (your name or studio) [War Within Us]: " cn
cn="${cn:-War Within Us}"
read -r -p "Two-letter country code (optional, e.g. IN): " country
dname="CN=${cn//,/\\,}, O=${cn//,/\\,}"
[ -z "$country" ] || dname="$dname, C=$country"

# The password goes to keytool through its environment, not its command line.
export WWU_UPLOAD_KEY_PASSWORD="$pw1"
keytool -genkeypair -keystore "$target" -storetype PKCS12 -alias "$alias_name" \
  -keyalg RSA -keysize 4096 -validity 10950 -dname "$dname" \
  -storepass:env WWU_UPLOAD_KEY_PASSWORD -keypass:env WWU_UPLOAD_KEY_PASSWORD
unset WWU_UPLOAD_KEY_PASSWORD pw1 pw2

echo
echo "Made $target (alias \"$alias_name\")."
echo
echo "Back up this file and its password now, in two separate safe places."
echo
echo "PowerShell, for this window (the password is asked for, not echoed):"
echo "  \$env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH = \"$target\""
echo "  \$env:GODOT_ANDROID_KEYSTORE_RELEASE_USER = \"$alias_name\""
echo "  \$env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD = [Net.NetworkCredential]::new('', (Read-Host -AsSecureString 'Upload key password')).Password"
echo "  bash tools/build_release.sh android"
echo
echo "Git Bash, for this shell:"
echo "  export GODOT_ANDROID_KEYSTORE_RELEASE_PATH=\"$target\""
echo "  export GODOT_ANDROID_KEYSTORE_RELEASE_USER=\"$alias_name\""
echo "  read -r -s -p 'Upload key password: ' GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD; echo; export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD"
echo "  tools/build_release.sh android"
echo
echo "The path and alias are not secret and may be set permanently (PowerShell):"
echo "  [Environment]::SetEnvironmentVariable('GODOT_ANDROID_KEYSTORE_RELEASE_PATH', '$target', 'User')"
echo "  [Environment]::SetEnvironmentVariable('GODOT_ANDROID_KEYSTORE_RELEASE_USER', '$alias_name', 'User')"
echo "Keep the password out of permanent settings and out of every file in the repo."
