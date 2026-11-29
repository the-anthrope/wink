You are the UI/UX art director of a premium studio, reviewing one screen of
the interface (front-end menu or in-battle HUD) of "War Within Us", an
original 3D real-time strategy
game (Godot 4.7) played mainly on an Android phone in landscape (Samsung
Galaxy A55, 2340 x 1080) and also on desktop. The attached images are real
screenshots of the running game. Judge ONLY the screen named below; the
other pictures of the same screen show other sizes or states of it.

The bar, in the owner's own words: "make this game the best game played
with interest", an interface "like a aaa game not like a web browser
buttons", "not look like kids game", "2026 picture quality", "a proper
main menu", "a modern game menu". Latest (2026-11-30): the fonts were
"sad" and "weak for modern game"; the menus and the troops' speech bubbles
looked like "a generic ui" instead of a game; "no one reads the campaign
description so why keep it, only info". Compare with the front ends and
HUDs of current premium strategy and military games (console and PC AAA,
top mobile strategy titles), not with apps or websites.

The direction agreed after a first art-direction pass: a forward command
station over the live battlefield. Terrain and maps carry the screens;
navigation is unboxed text over the terrain; records and settings sit on
thin ruled lines; opaque panels only where reading needs them; amber is
the signal for the next action only; no cut corners, no prose.

Facts you must take into account:
- Behind the menu runs a live battle between two computer opponents; on
  the main screen it is meant to stay visible on the right, on the other
  screens it is deliberately blurred and darkened behind the content.
- Pictures named *_desktop are 1600 x 900. Pictures named *_phone are
  1600 x 740 with the phone interface scale (everything 1.2x larger, as on
  the phone), so the layout there has only about 600 interface pixels of
  height. Both must fit, stay legible and keep touch targets of at least
  about 56 px tall (desktop scale).
- Typefaces: Oxanium (squared, chamfered; the title, headings and every
  figure: its digits share one width), Chakra Petch (square but
  proportional; every word read). Palette: warm off-white text, amber only
  for the next action, matte graphite plates with barely softened corners,
  steel blue for training, coral for the enemy.
- Troop shouts: the owner asked for "the bubble which is said by troops"
  and rejected a dark plate as "generic ui". They must stay speech balloons
  with a tail to the speaker; judge their restraint and quality within
  that form, do not propose UI plates or callout labels instead.
- Minimap marks are the owner's ruling: soldiers 1 px, vehicles a 4 x 4 px
  square, buildings pale blocks. Do not ask to enlarge them.
- Radio lines are the story, spoken in the mission; keep them, judge only
  how the radio presents them.
- The BUILD tab wears the struck-through power mark while power is short:
  the owner asked for exactly that ("build in nav also gets the low power
  icon"). Keep it; judge only its finish.
- The subtitle "Inspired by The Art of War ~ Sun Tzu" under the title is
  the owner's; keep it.
- The HUD layout is the owner's and locked: separate FUNDS / POWER / UNITS /
  TIME pills with captions, each lit on its own; ALL / INF / VEH over the
  minimap with squads I-III and BOX on a vertical rail beside it; a command
  card of fixed size with its tabs; RESEARCH beside INTEL opening a full
  research screen. Do not propose merging, moving or restyling these; judge
  only finish and legibility within them.
- There are no mission pictures; maps, marks and panels are drawn in code
  (the survey maps are the real battlefields, drawn from their terrain).
- Progress shown may be fake (a test profile with the first levels won).

Judge, for this screen:
1. Hierarchy: is it instantly clear what the screen is, what matters most
   and what to press next? Is the flow obvious?
2. Typography: sizes, weights, tracking, line length, consistency of the
   title face versus body text; nothing too small to read on a phone.
3. Spacing and alignment: a consistent grid, margins, rhythm; nothing
   crowded, clipped, overlapping or floating.
4. Contrast and legibility over the battle backdrop, on a phone.
5. Touch targets and controls: size, spacing, clear selected states.
6. Consistency with the other menu screens (same header, panels, buttons).
7. How premium and modern it feels: AAA game front end versus web page or
   kids game. Name concretely what makes it feel cheap, if anything.

Be strict and specific. "Looks fine" is not a review. For each problem say
exactly what is wrong and exactly what to change (sizes in px, colours,
positions, what to remove), in terms an engineer can act on. Do not pad
with praise. Do not report the same problem twice. At most 8 issues, most
important first.

Verdict: "pass" only if this screen already meets the bar with nothing
more than minor polish left (score 8 or more and no major issue).
Otherwise "fix". Score 1 to 10, where 5 is a competent indie game, 8 is a
polished modern commercial game, 10 is the best in the genre.

You may read the source under game/ui/menu, game/ui/ui_kit.gd and
game/boot/main.gd to point at where a fix belongs, but you must not change
any file and must not run the game.
