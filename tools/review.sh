#!/usr/bin/env bash
# Visual review loop. Renders every reviewed item, then asks Codex for a
# strict verdict on each one, one item per request.
#
#   tools/review.sh capture            render all pictures to build/review/shots
#   tools/review.sh review [id ...]    review the given items (all if none)
#   tools/review.sh failing            print the ids still marked "fix"
#   tools/review.sh summary            write build/review/summary.md
#   tools/review.sh batch              all of it at once, plus the sound code,
#                                      logged to build/review/batch.log
#
# Items are listed in tools/review/items.txt. Verdicts land in
# build/review/verdicts/<id>.json. Set REVIEW_OUT to use another folder, so
# several people can review at once. Needs Godot and the Codex CLI.
set -euo pipefail
source "$(dirname "$0")/env.sh"

OUT="${REVIEW_OUT:-$BUILD_DIR/review}"
SHOTS="$OUT/shots"
VERD="$OUT/verdicts"
HERE="$REPO_ROOT/tools/review"
JOBS="${REVIEW_JOBS:-4}"

capture() {
  require_godot
  rm -rf "$SHOTS"
  mkdir -p "$SHOTS/mobile"
  for n in $(seq 0 10); do
    "$GODOT" --path "$GAME_DIR" --resolution 1600x900 res://tools/preview.tscn -- "$SHOTS/b$n.png" "b$n" >/dev/null 2>&1
  done
  "$GODOT" --path "$GAME_DIR" --resolution 1600x900 res://tools/preview.tscn -- "$SHOTS/units_close.png" close >/dev/null 2>&1
  "$GODOT" --path "$GAME_DIR" --resolution 1600x900 res://tools/wall_view.tscn -- "$SHOTS" >/dev/null 2>&1
  "$GODOT" --path "$GAME_DIR" --resolution 1600x900 -- --play --fight --out="$SHOTS" >/dev/null 2>&1
  "$GODOT" --path "$GAME_DIR" --resolution 1600x900 -- --shot="$SHOTS/menu.png,5" >/dev/null 2>&1
  "$GODOT" --path "$GAME_DIR" --rendering-method mobile --resolution 1600x740 -- --play --fight --out="$SHOTS/mobile" >/dev/null 2>&1
  echo "Captured $(find "$SHOTS" -name '*.png' | wc -l) pictures in $SHOTS"
}

review_one() {
  local id="$1" imgs="$2" desc="$3"
  local args=()
  IFS=',' read -ra files <<< "$imgs"
  for f in "${files[@]}"; do
    f="$(echo "$f" | xargs)"
    if [ ! -f "$SHOTS/$f" ]; then
      echo "$id: missing picture $f" >&2
      return 1
    fi
    args+=(-i "$SHOTS/$f")
  done
  {
    cat "$HERE/prompt.md"
    if [ -f "$HERE/changes.md" ]; then
      printf '\n---\n'
      cat "$HERE/changes.md"
      printf '\n---\n'
    fi
    printf '\nITEM: %s\nWHAT IT IS: %s\nPICTURES, in order: %s\n' "$id" "$desc" "$imgs"
  } | codex exec -s read-only --skip-git-repo-check --ephemeral -C "$REPO_ROOT" \
      --output-schema "$HERE/schema.json" -o "$VERD/$id.json" "${args[@]}" - \
      >"$VERD/$id.log" 2>&1 || { echo "$id: codex failed, see $VERD/$id.log" >&2; return 1; }
  python -c "import json,sys; d=json.load(open(sys.argv[1])); print('%-22s %-4s %2d  %s' % (d['item'], d['verdict'], d['score'], d['summary'][:90]))" "$VERD/$id.json"
}

review() {
  mkdir -p "$VERD"
  local want=("$@")
  local running=0
  while IFS='|' read -r id imgs desc; do
    id="$(echo "$id" | xargs)"
    [ -z "$id" ] && continue
    case "$id" in \#*) continue ;; esac
    if [ ${#want[@]} -gt 0 ] && [[ ! " ${want[*]} " =~ " $id " ]]; then
      continue
    fi
    review_one "$id" "$imgs" "$desc" &
    running=$((running + 1))
    if [ "$running" -ge "$JOBS" ]; then
      wait -n || true
      running=$((running - 1))
    fi
  done < "$HERE/items.txt"
  wait || true
}

failing() {
  python - "$VERD" <<'PY'
import json, os, sys
d = sys.argv[1]
for f in sorted(os.listdir(d)):
    if f.endswith('.json'):
        v = json.load(open(os.path.join(d, f)))
        if v['verdict'] != 'pass':
            print(f[:-5])
PY
}

summary() {
  python - "$VERD" "$OUT/summary.md" <<'PY'
import json, os, sys
d, out = sys.argv[1], sys.argv[2]
rows = []
for f in sorted(os.listdir(d)):
    if f.endswith('.json'):
        rows.append(json.load(open(os.path.join(d, f))))
lines = ['# Review summary', '', '| Item | Verdict | Score | Summary |', '|---|---|---|---|']
for r in rows:
    lines.append('| %s | %s | %d | %s |' % (r['item'], r['verdict'], r['score'], r['summary'].replace('|', '/')))
for r in rows:
    if r['issues']:
        lines += ['', '## %s (%s, %d)' % (r['item'], r['verdict'], r['score'])]
        for i in r['issues']:
            lines.append('- **%s**: %s. Fix: %s. Where: %s' % (i['severity'], i['problem'], i['fix'], i['where']))
open(out, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
print('Wrote', out, '-', sum(1 for r in rows if r['verdict'] == 'pass'), 'of', len(rows), 'pass')
PY
}

## Everything at once, one item at a time so the account's limits hold:
## fresh pictures, every visual item, the sound code, one summary. All of it
## is logged to $OUT/batch.log.
batch() {
  mkdir -p "$OUT"
  local log="$OUT/batch.log"
  {
    echo "== batch review $(date '+%Y-%m-%d %H:%M')"
    echo "== capture"
    capture
    echo "== visual items"
    JOBS="${REVIEW_JOBS:-1}" review
    echo "== sound"
    { cat "$HERE/sound_prompt.md"; printf '\n---\n'; cat "$HERE/changes.md"; } \
      | codex exec -s read-only --skip-git-repo-check --ephemeral -C "$REPO_ROOT" -o "$OUT/sound_review.md" - \
      >"$OUT/sound_review.log" 2>&1 && echo "sound review: $OUT/sound_review.md" || echo "sound review failed, see $OUT/sound_review.log"
    echo "== summary"
    summary
    echo "== done $(date '+%H:%M')"
  } 2>&1 | tee -a "$log"
}

cmd="${1:-}"
shift || true
case "$cmd" in
  capture) capture ;;
  review) review "$@" ;;
  failing) failing ;;
  summary) summary ;;
  batch) batch ;;
  *) echo "Usage: tools/review.sh capture | review [id ...] | failing | summary | batch" >&2; exit 2 ;;
esac
