#!/usr/bin/env bash
# Review loop for the front-end menu and the in-battle HUD. Renders every menu screen at desktop
# size (1600x900) and at a phone's shape with the phone interface scale
# (1600x740, --phone-ui), then asks two reviewers for a strict verdict per
# screen: Codex (verdicts/) and Antigravity's agy (verdicts-agy/). Choose
# with REVIEWERS="codex agy" (the default), "codex" or "agy".
#
#   tools/review_menu.sh capture [round]          pictures to build/review-menu/<round>/shots
#   tools/review_menu.sh review [round] [id ...]  verdicts to build/review-menu/<round>/verdicts
#   tools/review_menu.sh summary [round]          build/review-menu/<round>/summary.md
#   tools/review_menu.sh all [round]              all three
#
# round defaults to "latest". Screens and the pictures each verdict sees
# are listed below. Needs Godot and the Codex and agy CLIs. agy runs in
# its read-only plan mode: it may open the pictures and nothing else.
set -euo pipefail
source "$(dirname "$0")/env.sh"

ROUND="${2:-latest}"
OUT="$BUILD_DIR/review-menu/$ROUND"
SHOTS="$OUT/shots"
VERD="$OUT/verdicts"
VERD_AGY="$OUT/verdicts-agy"
REVIEWERS="${REVIEWERS:-codex agy}"
HERE="$REPO_ROOT/tools/review"
JOBS="${REVIEW_JOBS:-3}"
WAIT="${SHOT_SECONDS:-4}"

# name | menu switches
SHOT_LIST=(
  "main|--menu=main --fake-progress --fake-save"
  "main_fresh|--menu=main --fresh"
  "campaign|--menu=campaign --fake-progress"
  "campaign_fresh|--menu=campaign --fresh"
  "briefing|--menu=briefing:m3 --fake-progress"
  "briefing_won|--menu=briefing:m2 --fake-progress"
  "skirmish|--menu=skirmish --fresh"
  "settings|--menu=settings"
  "confirm|--menu=confirm"
)

# id | pictures | what it is
ITEMS=(
  "main|main_desktop.png,main_phone.png,main_fresh_desktop.png|The main screen over the live battle: the game title and its subtitle, then one column on the left: CONTINUE (only when a saved battle exists) with the battle in progress under it and a small REVIEW BRIEFING, CAMPAIGN with the next operation (or the record), SKIRMISH, QUIT (desktop only). Settings is the cog top right with the version beside it; the right side is left open on the battlefield. Third picture: a fresh profile with no save."
  "campaign|campaign_desktop.png,campaign_phone.png,campaign_fresh_phone.png|The campaign as a NATO-style operations overlay on the real province (rendered top-down by the game engine): the main axis of advance from the firebase to the Keep, phase lines PL ASKEL and PL TARN, every level an objective outline (OBJ MILL, OBJ HILL 412...) numbered T1, T2, 1-7, SECURED with stars once won, NEXT ringed in amber, locked ones grey and dashed, joined in play order. The dossier on the right: chapter, title, place and day, the level's own battlefield seen from above, best time, score, stars, par, OPEN BRIEFING. Third picture: a fresh profile, with SKIP TRAINING."
  "briefing|briefing_desktop.png,briefing_phone.png,briefing_won_desktop.png|A mission briefing: chapter, title, place and day; the mission's real battlefield rendered top-down by the game engine, with NATO APP-6 symbols over it (your HQ a blue rectangle with its staff, the enemy's HQ, defences and production as red diamonds), the objective as a named OBJ outline and the axis of advance from your start to it; objectives beside it; record, side, difficulty and START in the rail on the right. Third picture: a level already won (REPLAY)."
  "skirmish|skirmish_desktop.png,skirmish_phone.png|The skirmish setup: the battlefield rendered top-down by the game engine with NATO APP-6 marks (your HQ, enemy HQ, hill forts, supply bases as hostile symbols; bridges and fords as crossing signs) and HQ labels; how to win and the key beside it; side, difficulty with its four figures, and PLAY in the rail."
  "settings|settings_desktop.png,settings_phone.png,confirm_desktop.png|The settings screen as a console of ruled rows: sound, music, full screen or vibration, 60 fps; replay training and credits; reset progress set apart below. Third picture: the confirmation dialog for the reset."
  "battle_menus|pause_desktop.png,pause_phone.png,victory_desktop.png,defeat_phone.png|The menus over a battle: the pause menu (RESUME, settings rows, RESTART, leave), then the victory screen (time, stars, score, what next) and the defeat screen. They share the front end's type and controls."
  "hud|hud_desktop.png,hud_phone.png|The in-battle HUD (a mission with a base), in the owner's locked layout: FUNDS, POWER and UNITS as separate pills with captions (each opens its own page when tapped); RESEARCH, INTEL, the TIME figure and pause in one strip top right with the objectives under them; the radio with the speaker's portrait; ALL / INF / VEH over the minimap and squads I-III with BOX on the rail beside it; the command card bottom right with its tiles and tabs (BUILD, INFANTRY, ARMOUR, SELECTED); a building site waiting for power."
  "shouts|shouts_desktop.png|Enemy soldiers calling out in speech balloons over their heads: an oval balloon with a curved tail into the speaker, the words in shouted capitals (LAST STAND! in red, with a short shake), two at most at once. Judge only the balloons: do they read as something the troops say, and are they well made?"
)

capture_one() {
  local name="$1" args="$2" kind="$3"
  local res="1600x900" extra=""
  if [ "$kind" = "phone" ]; then res="1600x740"; extra="--phone-ui"; fi
  # shellcheck disable=SC2086
  "$GODOT" --path "$GAME_DIR" --resolution "$res" -- $args $extra --shot="$SHOTS/${name}_${kind}.png,$WAIT" >/dev/null 2>&1 || true
  [ -f "$SHOTS/${name}_${kind}.png" ] && echo "  ${name}_${kind}" || echo "  ${name}_${kind}: FAILED" >&2
}

capture() {
  require_godot
  rm -rf "$SHOTS"
  mkdir -p "$SHOTS"
  local running=0
  for entry in "${SHOT_LIST[@]}"; do
    local name="${entry%%|*}" args="${entry#*|}"
    for kind in desktop phone; do
      capture_one "$name" "$args" "$kind" &
      running=$((running + 1))
      if [ "$running" -ge "$JOBS" ]; then
        wait -n || true
        running=$((running - 1))
      fi
    done
  done
  wait || true
  # The HUD and the shout bubbles, from a mission with a base (level_shot).
  "$GODOT" --path "$GAME_DIR" --resolution 1600x900 --script res://tools/level_shot.gd -- m2 "$SHOTS/hud_desktop.png" 5 features >/dev/null 2>&1 || true
  "$GODOT" --path "$GAME_DIR" --resolution 1600x740 --script res://tools/level_shot.gd -- m2 "$SHOTS/hud_phone.png" 5 features --phone-ui >/dev/null 2>&1 || true
  "$GODOT" --path "$GAME_DIR" --resolution 1600x900 --script res://tools/level_shot.gd -- m2 "$SHOTS/shouts_desktop.png" 3 features >/dev/null 2>&1 || true
  # The menus over a battle.
  "$GODOT" --path "$GAME_DIR" --resolution 1600x900 --script res://tools/level_shot.gd -- m2 "$SHOTS/pause_desktop.png" 4 pause >/dev/null 2>&1 || true
  "$GODOT" --path "$GAME_DIR" --resolution 1600x740 --script res://tools/level_shot.gd -- m2 "$SHOTS/pause_phone.png" 4 pause --phone-ui >/dev/null 2>&1 || true
  "$GODOT" --path "$GAME_DIR" --resolution 1600x900 --script res://tools/level_shot.gd -- m2 "$SHOTS/victory_desktop.png" 6 end >/dev/null 2>&1 || true
  "$GODOT" --path "$GAME_DIR" --resolution 1600x740 --script res://tools/level_shot.gd -- m2 "$SHOTS/defeat_phone.png" 6 lose --phone-ui >/dev/null 2>&1 || true
  echo "Captured $(find "$SHOTS" -name '*.png' | wc -l) pictures in $SHOTS"
}

# The same review by agy, in its read-only plan mode: the pictures are
# named by path and opened with its file viewer.
review_one_agy() {
  local id="$1" imgs="$2" desc="$3"
  IFS=',' read -ra files <<< "$imgs"
  local list=""
  for f in "${files[@]}"; do
    if [ ! -f "$SHOTS/$f" ]; then
      echo "$id (agy): missing picture $f" >&2
      return 1
    fi
    list+="$SHOTS/$f"$'\n'
  done
  local prompt
  prompt="$({
    sed '/^You may read the source under/,$d' "$HERE/menu_prompt.md"
    if [ -f "$OUT/changes.md" ]; then
      printf '\n---\nChanges since the last review:\n'
      cat "$OUT/changes.md"
      printf '\n---\n'
    fi
    printf '\nDo not run any shell command and do not change any file. Use only your file viewing tool to open the image files listed below; they are inside your workspace.\n'
    printf '\nITEM: %s\nWHAT IT IS: %s\nPICTURES, in order (open and look at each before judging):\n%s\nReply with the verdict as one JSON object matching the schema, nothing else.\n' "$id" "$desc" "$list"
  })"
  timeout 1200 agy -p "$prompt" --json-schema "$HERE/schema.json" --output-format json --add-dir "$SHOTS" \
      --mode plan --print-timeout 1100s >"$VERD_AGY/$id.raw" 2>"$VERD_AGY/$id.log" \
      || { echo "$id: agy failed, see $VERD_AGY/$id.log" >&2; return 1; }
  python "$HERE/agy_verdict.py" "$VERD_AGY/$id.raw" "$VERD_AGY/$id.json" "$id" \
      || { echo "$id: agy gave no verdict, see $VERD_AGY/$id.raw" >&2; return 1; }
}

review_one() {
  local id="$1" imgs="$2" desc="$3"
  local args=()
  IFS=',' read -ra files <<< "$imgs"
  for f in "${files[@]}"; do
    if [ ! -f "$SHOTS/$f" ]; then
      echo "$id: missing picture $f" >&2
      return 1
    fi
    args+=(-i "$SHOTS/$f")
  done
  {
    cat "$HERE/menu_prompt.md"
    if [ -f "$OUT/changes.md" ]; then
      printf '\n---\nChanges since the last review:\n'
      cat "$OUT/changes.md"
      printf '\n---\n'
    fi
    printf '\nITEM: %s\nWHAT IT IS: %s\nPICTURES, in order: %s\n' "$id" "$desc" "$imgs"
  } | codex exec -s read-only --skip-git-repo-check --ephemeral -C "$REPO_ROOT" \
      --output-schema "$HERE/schema.json" -o "$VERD/$id.json" "${args[@]}" - \
      >"$VERD/$id.log" 2>&1 || { echo "$id: codex failed, see $VERD/$id.log" >&2; return 1; }
  python -c "import json,sys; d=json.load(open(sys.argv[1], encoding='utf-8')); print('%-12s %-4s %2d  codex  %s' % (d['item'], d['verdict'], d['score'], d['summary'][:90]))" "$VERD/$id.json"
}

review() {
  mkdir -p "$VERD" "$VERD_AGY"
  local want=("$@")
  local running=0
  for entry in "${ITEMS[@]}"; do
    IFS='|' read -r id imgs desc <<< "$entry"
    if [ ${#want[@]} -gt 0 ] && [[ ! " ${want[*]} " =~ " $id " ]]; then
      continue
    fi
    for who in $REVIEWERS; do
      if [ "$who" = "agy" ]; then
        review_one_agy "$id" "$imgs" "$desc" &
      else
        review_one "$id" "$imgs" "$desc" &
      fi
      running=$((running + 1))
      if [ "$running" -ge "$JOBS" ]; then
        wait -n || true
        running=$((running - 1))
      fi
    done
  done
  wait || true
}

summary() {
  python "$HERE/menu_summary.py" "$VERD" "$VERD_AGY" "$OUT/summary.md"
}

cmd="${1:-}"
case "$cmd" in
  capture) capture ;;
  review) shift 2 2>/dev/null || shift; review "$@" ;;
  summary) summary ;;
  all) capture; review; summary ;;
  *) echo "Usage: tools/review_menu.sh capture|review|summary|all [round] [id ...]" >&2; exit 2 ;;
esac
