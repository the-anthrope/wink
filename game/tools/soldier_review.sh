#!/usr/bin/env bash
# Renders the soldier viewer and copies its pictures into the review folder
# under the names the "soldiers" line of tools/review/items.txt asks for.
# Run after tools/review.sh capture (which empties the folder).
set -euo pipefail
source "$(dirname "$0")/../../tools/env.sh"
OUT="${REVIEW_OUT:-$BUILD_DIR/review}"
TMP="$OUT/soldier_view"
mkdir -p "$TMP" "$OUT/shots"
"$GODOT" --path "$GAME_DIR" --resolution 1600x900 res://tools/soldier_view.tscn -- "$TMP" >/dev/null 2>&1
"$GODOT" --path "$GAME_DIR" --resolution 1600x900 res://tools/soldier_view.tscn -- "$TMP" live >/dev/null 2>&1
cp "$TMP/a_aim.png" "$OUT/shots/soldier_close.png"
cp "$TMP/a_kneel.png" "$OUT/shots/soldier_kneel.png"
cp "$TMP/g_mix.png" "$OUT/shots/soldier_game.png"
cp "$TMP/l_seq1b.png" "$OUT/shots/soldier_motion.png"
cp "$TMP/c_die0.png" "$OUT/shots/soldier_death.png"
