# ui

The HUD. It holds no rules; it calls `Battle`, which issues orders.

| File | What it holds |
|---|---|
| `hud.gd` | Top bar (money, energy, units, clock), the strip over the minimap (ALL / INF / VEH, or HOME / ALL / IDLE with no vehicles), command card with tabs, placement bar, hints, alerts, the research and figures screens, pause and end screens. |
| `mil_sym.gd` | NATO APP-6 style map symbols and tactical graphics (objectives, axes of advance, phase lines) for the menus' maps. |
| `coach.gd` | The training coach: spotlight, marker, fingertip and instruction card for the training levels' "teach" steps. The HUD tells it what to point at. |
| `portrait.gd` | The radio's speaker portrait: a drawn face shown as a live camera feed. |
| `card_button.gd` | The big square command button: tap to act, hold to cancel or read. |
| `minimap.gd` | The field at a glance; tap or drag to move the camera. |
| `icons.gd` | Button pictures rendered from the real models. |
| `ui_kit.gd` | Colours, the two faces (Oxanium for headings and figures, Chakra Petch for words), small builders, haptics. |
| `menu/` | The front end: main, campaign (an operational map of the province with a dossier), briefing (the mission's ground from above), skirmish, settings, credits; `menu_kit.gd` holds their shared pieces, `survey_map.gd` draws a battlefield from its terrain as a survey map. |

Two manners, kept apart:

- **The battle HUD** (top pills, the strip and rail by the minimap, the
  command card, the research and figures screens) uses `UiKit.flat`: plates
  with two cut corners. Its layout is the owner's and is not restyled.
- **The front end and the menus over a battle** (main, campaign, briefing,
  skirmish, settings, credits, pause, victory, defeat) use `MenuKit.soft`:
  matte plates with barely softened corners, never cut, no gloss. Navigation
  is unboxed text; records and settings sit on ruled lines; pickers and
  switches share one track; amber marks the next action and nothing else.

`tools/review_menu.sh` shows every menu screen to two reviewers (Codex and
agy) and keeps their verdicts by round in `build/review-menu/`.

Rules for this folder:

- Landscape, thumbs first: commands bottom right, map and army shortcuts
  bottom left, money and energy always on top.
- Every touch target at least 48 dp.
- Production is reachable from anywhere: the INFANTRY and VEHICLES tabs
  queue at whichever building is free, so nobody has to find the barracks.
