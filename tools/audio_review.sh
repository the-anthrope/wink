#!/usr/bin/env bash
# Sound review rounds with Codex as the listener-by-analysis.
#
#   tools/audio_review.sh material <round>       record and measure everything into build/audio-review/<round>
#   tools/audio_review.sh weapons <round> [note] material, then Codex's weapons verdict (tools/review/sound_prompt.md)
#   tools/audio_review.sh music <round> [note]   material, then Codex's score verdict (tools/review/music_prompt.md)
#
# note: a file whose text is appended to the prompt as "This round" (what
# changed since the last round). Verdicts land in build/audio-review/<round>/
# verdict_weapons.md and verdict_music.md. Needs Godot, Python (numpy,
# scipy, soundfile, matplotlib), ffmpeg and the Codex CLI.
set -euo pipefail
source "$(dirname "$0")/env.sh"

round_dir() { echo "$BUILD_DIR/audio-review/$1"; }

material() {
  require_godot
  local out
  out="$(round_dir "$1")"
  mkdir -p "$out"
  # Freshly rendered sounds reach the game only through its import.
  "$GODOT" --headless --path "$GAME_DIR" --import >"$out/import.log" 2>&1 || true
  # The firefight and the score timelines, recorded from the game's own mixer.
  "$GODOT" --path "$GAME_DIR" --resolution 320x180 --write-movie "$out/fight.avi" --fixed-fps 30 \
    --script res://tools/audio_demo.gd -- fight >"$out/fight.log" 2>&1
  "$GODOT" --path "$GAME_DIR" --resolution 320x180 --write-movie "$out/score_quiet.avi" --fixed-fps 30 \
    --script res://tools/music_demo.gd -- "$out/curve_quiet.json" --no-sfx >"$out/score_quiet.log" 2>&1
  "$GODOT" --path "$GAME_DIR" --resolution 320x180 --write-movie "$out/score_mix.avi" --fixed-fps 30 \
    --script res://tools/music_demo.gd -- "$out/curve_mix.json" >"$out/score_mix.log" 2>&1
  # A real staged fight beside the player's base, through the game's own
  # event dispatch (destruction, visibility, the director), with its log.
  mkdir -p "$out/battle_shots"
  "$GODOT" --path "$GAME_DIR" --resolution 640x360 --write-movie "$out/battle.avi" --fixed-fps 30     -- --play --fight --musiclog --sfxlog --out="$out/battle_shots" >"$out/battle.log" 2>&1
  rm -rf "$out/battle_shots"
  python "$GAME_DIR/tools/audio_review.py" "$out" --fight "$out/fight.avi" --battle "$out/battle.avi" >"$out/review_weapons.log" 2>&1
  python "$GAME_DIR/tools/audio_review.py" "$out" --only music --score "$out/score_quiet.avi" --curve "$out/curve_quiet.json" \
    --scoremix "$out/score_mix.avi" --curvemix "$out/curve_mix.json" >"$out/review_music.log" 2>&1
  rm -f "$out/fight.avi" "$out/score_quiet.avi" "$out/score_mix.avi" "$out/battle.avi"
  # What these recordings were made with: mixer settings and asset hashes.
  python - "$GAME_DIR" "$out/capture_info.md" <<'PY'
import hashlib, os, re, sys
game, dst = sys.argv[1], sys.argv[2]
sfx = open(os.path.join(game, "view", "sfx.gd"), encoding="utf-8").read()
lines = ["# Capture info", ""]
for k in ("SCORE_DB", "WORLD_DB", "WORLD_VOICES", "MUSIC_DB", "AMBIENCE_DB", "FAR_BAND"):
    m = re.search(r"const %s := (.+)" % k, sfx)
    lines.append("- %s = %s" % (k, m.group(1) if m else "?"))
m = re.search(r"ceiling_db = ([-0-9.]+)", sfx)
lines.append("- master limiter ceiling = %s dBFS" % (m.group(1) if m else "?"))
lines += ["", "Asset md5 (first 10 hex):", ""]
a = os.path.join(game, "assets", "audio")
for f in sorted(os.listdir(a)):
    if f.endswith((".wav", ".ogg")):
        lines.append("- %s %s" % (f, hashlib.md5(open(os.path.join(a, f), "rb").read()).hexdigest()[:10]))
open(dst, "w", encoding="utf-8").write(chr(10).join(lines) + chr(10))
PY
  echo "material in $out"
}

ask() {
  local kind="$1" round="$2" note="${3:-}" out prompt imgs=()
  out="$(round_dir "$round")"
  prompt="$out/prompt_$kind.md"
  {
    if [ "$kind" = weapons ]; then cat "$REPO_ROOT/tools/review/sound_prompt.md"; else cat "$REPO_ROOT/tools/review/music_prompt.md"; fi
    printf '\n---\n\n## This round\n\nRound: %s. Material folder: `build/audio-review/%s` (relative to the repo root).\n\n' "$round" "$round"
    if [ -n "$note" ] && [ -f "$note" ]; then cat "$note"; fi
  } >"$prompt"
  if [ "$kind" = weapons ]; then
    for f in rifle_n mg_n bunker_n autocannon_n cannon_n atgun_n boom_small_n boom_veh_n rifle_f firefight; do
      [ -f "$out/$f.png" ] && imgs+=(-i "$out/$f.png")
    done
  else
    for f in score_timeline score_with_battle stems stingers; do
      [ -f "$out/$f.png" ] && imgs+=(-i "$out/$f.png")
    done
  fi
  codex exec -s read-only --skip-git-repo-check --ephemeral -C "$REPO_ROOT" -o "$out/verdict_$kind.md" "${imgs[@]}" - \
    <"$prompt" >"$out/codex_$kind.log" 2>&1
  head -2 "$out/verdict_$kind.md"
}

cmd="${1:-}"
shift || true
case "$cmd" in
  material) material "$1" ;;
  weapons) material "$1"; ask weapons "$1" "${2:-}" ;;
  music) material "$1"; ask music "$1" "${2:-}" ;;
  ask) ask "$1" "$2" "${3:-}" ;;
  *) echo "Usage: tools/audio_review.sh material|weapons|music <round> [note] | ask weapons|music <round> [note]" >&2; exit 2 ;;
esac
