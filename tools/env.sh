# Shared settings for the tools/ scripts. Source this file, do not run it.
# Everything downloaded lands in .tools/ at the repo root, which is ignored
# by git. Set GODOT to use an engine binary you already have.
# Runs on Linux, and on Windows under Git Bash.

GODOT_VERSION="4.7.2"

case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) IS_WINDOWS=1 ;;
  *) IS_WINDOWS=0 ;;
esac

# Prints a path in the form Godot and the Android tools accept: unchanged on
# Linux, C:/like/this on Windows (Git Bash's /c/like/this means nothing to
# them, and backslashes would break the editor settings file).
native_path() {
  if [ "$IS_WINDOWS" = 1 ]; then cygpath -m "$1"; else printf '%s\n' "$1"; fi
}

REPO_ROOT="$(native_path "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)")"
TOOLS_DIR="${TOOLS_DIR:-$REPO_ROOT/.tools}"
GAME_DIR="$REPO_ROOT/game"
BUILD_DIR="$REPO_ROOT/build"

# On Windows the _console build is used so that headless runs print to the
# terminal; open the editor with the other .exe in the same folder.
if [ "$IS_WINDOWS" = 1 ]; then
  GODOT_BIN="Godot_v${GODOT_VERSION}-stable_win64_console.exe"
  GODOT_ZIP_SLUG="win64.exe.zip"
  GODOT_ZIP_PLATFORM="windows.64"
  GODOT_CONFIG_DIR="$(native_path "$APPDATA")/Godot"
  GODOT_DATA_DIR="$GODOT_CONFIG_DIR"
else
  GODOT_BIN="Godot_v${GODOT_VERSION}-stable_linux.x86_64"
  GODOT_ZIP_SLUG="linux.x86_64.zip"
  GODOT_ZIP_PLATFORM="linux.64"
  GODOT_CONFIG_DIR="$HOME/.config/godot"
  GODOT_DATA_DIR="$HOME/.local/share/godot"
fi
GODOT="${GODOT:-$TOOLS_DIR/godot/$GODOT_BIN}"
GODOT_TEMPLATES_DIR="$GODOT_DATA_DIR/export_templates/${GODOT_VERSION}.stable"

ANDROID_HOME="${ANDROID_HOME:-$TOOLS_DIR/android-sdk}"
export ANDROID_HOME
# Debug signing key, kept in the repo on purpose so that every debug build
# from any machine carries the same signature and installs over the last
# one. It uses the standard public Android debug credentials and protects
# nothing. Release builds must use a private key that is never committed.
DEBUG_KEYSTORE="$REPO_ROOT/tools/debug.keystore"

require_godot() {
  if [ ! -x "$GODOT" ]; then
    echo "Godot $GODOT_VERSION not found at $GODOT. Run tools/setup_godot.sh first." >&2
    exit 1
  fi
}
