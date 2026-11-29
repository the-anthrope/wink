#!/usr/bin/env bash
# Starts a match on the connected phone and prints the game's PERF lines.
#
#   tools/phone_perf.sh [device] [seconds]
#
# The phone must be reachable by adb (USB, or Wi-Fi: adb connect IP:PORT),
# the debug build installed, and the screen unlocked. It launches the game,
# waits for the menu, taps PLAY, then reads the log for the given time.
set -euo pipefail
source "$(dirname "$0")/env.sh"
ADB="$REPO_ROOT/.tools/android-sdk/platform-tools/adb.exe"
[ -x "$ADB" ] || ADB=adb
DEV="${1:-}"
SECS="${2:-40}"
A=("$ADB")
[ -n "$DEV" ] && A+=(-s "$DEV")
"${A[@]}" shell am force-stop com.warwithinus.game || true
"${A[@]}" logcat -c
"${A[@]}" shell monkey -p com.warwithinus.game -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 22
# PLAY sits at the foot of the menu column: about 20% across, 87% down.
size=$("${A[@]}" shell wm size | tail -1 | sed 's/.*: //')
w=${size%x*}; h=${size#*x}
if [ "$w" -lt "$h" ]; then t=$w; w=$h; h=$t; fi
"${A[@]}" shell input tap $((w * 20 / 100)) $((h * 87 / 100))
sleep "$SECS"
"${A[@]}" logcat -d -s godot:* | grep -E "PERF|ERROR" || echo "no PERF lines (is it a debug build, and did PLAY get tapped?)"
