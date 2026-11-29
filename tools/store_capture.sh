#!/usr/bin/env bash
# Takes every in-game picture the store pages use, with the desktop
# renderer, into build/store_raw/ (key art without the interface, and
# screenshots with the desktop, phone and tablet interfaces). Then
# `python -I tools/store_art.py` turns them into store/art/ and
# store/screenshots/. Needs a GPU and a display; takes about five minutes.
# Usage: tools/store_capture.sh [name ...]   (no names: all of them)
set -euo pipefail
source "$(dirname "$0")/env.sh"
require_godot

RAW="$BUILD_DIR/store_raw"
mkdir -p "$RAW"
JOBS="${JOBS:-3}"

# name | size | arguments for game/tools/store_shots.gd (and boot/main.gd)
SHOTS=(
  # Key art: no interface, an evening sun, the fight's effects turned up.
  "ka_push|3840x2160|--scene=push --level=m7 --mood=dusk --cine --wait=8 --cam=61,68,11,30,20,28"
  "ka_wide|3840x2160|--scene=push --level=m7 --mood=dusk --cine --wait=8 --cam=62,67,14,28,20,30"
  "ka_vert|1800x2700|--scene=push --level=m7 --mood=dusk --cine --wait=8 --cam=61,69,13,34,14,30"
  "ka_bridge|3840x2160|--scene=bridge --level=m7 --mood=dusk --cine --wait=9 --cam=48,50,13,32,-30,30"
  # Desktop interface (Steam).
  "d_push|1920x1080|--scene=push --hud --level=m7 --wait=10"
  "d_radio|1920x1080|--scene=radio --level=m7"
  "d_keep|1920x1080|--scene=keep --hud --level=m7 --wait=13"
  "d_base|1920x1080|--scene=base --play"
  "d_research|1920x1080|--scene=research --play"
  "d_menu|1920x1080|--scene=menu --menu=main --fake-progress --fake-save --wait=5"
  "d_campaign|1920x1080|--scene=menu --menu=campaign --fake-progress --wait=4"
  "d_briefing|1920x1080|--scene=menu --menu=briefing:m7 --fake-progress --wait=4"
  # Phone interface (Google Play phone screenshots).
  "p_push|1920x1080|--scene=push --hud --level=m7 --wait=10 --phone-ui"
  "p_radio|1920x1080|--scene=radio --level=m7 --phone-ui"
  "p_keep|1920x1080|--scene=keep --hud --level=m7 --wait=13 --phone-ui"
  "p_base|1920x1080|--scene=base --play --phone-ui"
  "p_research|1920x1080|--scene=research --play --phone-ui"
  "p_campaign|1920x1080|--scene=menu --menu=campaign --fake-progress --wait=4 --phone-ui"
  # Tablet interface (Google Play 10-inch tablet screenshots).
  "t_push|2560x1600|--scene=push --hud --level=m7 --wait=10 --phone-ui"
  "t_radio|2560x1600|--scene=radio --level=m7 --phone-ui"
  "t_base|2560x1600|--scene=base --play --phone-ui"
  "t_campaign|2560x1600|--scene=menu --menu=campaign --fake-progress --wait=4 --phone-ui"
)

want=" $* "
run_one() {
  local name="$1" size="$2" args="$3"
  # shellcheck disable=SC2086
  if timeout 180 "$GODOT" --path "$GAME_DIR" --resolution 1920x1080 --script res://tools/store_shots.gd -- \
      --size="$size" --out="$RAW/$name.png" $args >"$RAW/$name.log" 2>&1 && [ -f "$RAW/$name.png" ]; then
    echo "ok    $name"
  else
    echo "FAIL  $name (see $RAW/$name.log)" >&2
  fi
}

for line in "${SHOTS[@]}"; do
  IFS='|' read -r name size args <<<"$line"
  if [ $# -gt 0 ] && [[ "$want" != *" $name "* ]]; then
    continue
  fi
  while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do
    wait -n || true
  done
  run_one "$name" "$size" "$args" &
done
wait
echo "Pictures in $RAW"
