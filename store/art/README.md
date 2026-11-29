# Store graphics

Every graphic the Google Play and Steam pages need, at the stores' exact sizes.
All of it is made from the game itself: in-engine renders of staged battles,
real screenshots, and the logo drawn with the game's own brand code
(`game/tools/brand_render.py`: the emblem in its rangefinder ring, the Saira
Stencil One title, the amber rule and tagline), so it matches the splash and
the app icon.

## Regenerate

From the repo root (PowerShell or Git Bash; needs the GPU and a display, about
two minutes, then half a minute):

```
bash tools/store_capture.sh
python -I tools/store_art.py
```

- `tools/store_capture.sh` runs the game with `game/tools/store_shots.gd`,
  which stages each scene (armies, a fight, the camera, the interface) and
  saves the in-game pictures to `build/store_raw/` (ignored by git). Pass
  names to retake only some, for example `bash tools/store_capture.sh ka_push d_radio`.
- `tools/store_art.py` grades and crops the renders, lays the logo on them,
  writes everything below and checks every size, colour mode and file size
  (it exits non-zero if a store rule is broken).

The battles are live simulation, so each capture differs a little (where a
shell lands, which tank brews up). Look the new set over before uploading.

## Google Play (`store/art/play/`)

| File | Pixels | Size | Slot |
|---|---|---|---|
| `play_icon_512.png` | 512 x 512 | 0.20 MB | App icon: 32-bit PNG, full bleed and fully opaque (Play rounds the corners) |
| `play_feature_1024x500.png` | 1024 x 500 | 0.64 MB | Feature graphic: 24-bit PNG, no alpha |
| `phone_01_radio.png` | 1920 x 1080 | 2.06 MB | Phone screenshot: the bridge assault, the enemy commander on the radio |
| `phone_02_push.png` | 1920 x 1080 | 2.33 MB | Phone screenshot: armoured push, army selected |
| `phone_03_base.png` | 1920 x 1080 | 2.34 MB | Phone screenshot: base, BUILD menu open |
| `phone_04_research.png` | 1920 x 1080 | 2.33 MB | Phone screenshot: RESEARCH tab |
| `phone_05_keep.png` | 1920 x 1080 | 2.32 MB | Phone screenshot: assault on the Keep's walls, bunkers and guns |
| `phone_06_campaign.png` | 1920 x 1080 | 0.49 MB | Phone screenshot: campaign map |
| `tablet10_01_radio.png` | 2560 x 1600 | 4.10 MB | 10-inch tablet screenshot: the bridge assault |
| `tablet10_02_push.png` | 2560 x 1600 | 4.63 MB | 10-inch tablet screenshot: armoured push |
| `tablet10_03_base.png` | 2560 x 1600 | 4.64 MB | 10-inch tablet screenshot: base, BUILD menu open |
| `tablet10_04_campaign.png` | 2560 x 1600 | 0.86 MB | 10-inch tablet screenshot: campaign map |

Phone and tablet screenshots use the phone interface (`--phone-ui`, the
larger touch layout). Phone shots are 16:9 at 1920 x 1080, inside Play's
limit of a long side no more than twice the short side (the test phone's
2340 x 1080 would break it). All screenshots are 24-bit PNG with no alpha.

## Steam (`store/art/steam/`)

| File | Pixels | Size | Slot |
|---|---|---|---|
| `header_capsule_920x430.png` | 920 x 430 | 0.49 MB | Header capsule |
| `small_capsule_462x174.png` | 462 x 174 | 0.11 MB | Small capsule (logo only, no tagline, so it reads at this size) |
| `main_capsule_1232x706.png` | 1232 x 706 | 1.06 MB | Main capsule |
| `vertical_capsule_748x896.png` | 748 x 896 | 0.71 MB | Vertical capsule |
| `library_capsule_600x900.png` | 600 x 900 | 0.61 MB | Library capsule |
| `library_hero_3840x1240.png` | 3840 x 1240 | 6.18 MB | Library hero: artwork only, no text or logo |
| `library_logo_1280x720.png` | 1280 x 720 | 0.31 MB | Library logo: transparent PNG |
| `page_background_1438x810.png` | 1438 x 810 | 1.03 MB | Store page background (optional): darkened, fading to near black at the edges |

No capsule carries review quotes, awards, prices, discounts or "out now"
text: only the game's art, its name and the tagline MONEY · POWER · SUPPLY.

## Steam screenshots (`store/screenshots/steam/`)

| File | Pixels | Size | Shows |
|---|---|---|---|
| `steam_01_radio.png` | 1920 x 1080 | 2.35 MB | The river bridge at Warden's Keep stormed, Col. Kade on the radio |
| `steam_02_push.png` | 1920 x 1080 | 2.65 MB | Armoured push in open country, army selected, a radio briefing |
| `steam_03_keep.png` | 1920 x 1080 | 2.63 MB | Armour at the Keep's double walls under its bunkers and guns |
| `steam_04_base.png` | 1920 x 1080 | 2.42 MB | Base building: a factory being placed, its build radius, the BUILD menu |
| `steam_05_research.png` | 1920 x 1080 | 2.57 MB | The base with the RESEARCH tab open |
| `steam_06_campaign.png` | 1920 x 1080 | 0.54 MB | Campaign map |
| `steam_07_briefing.png` | 1920 x 1080 | 0.51 MB | Mission briefing (Warden's Keep) |
| `steam_08_menu.png` | 1920 x 1080 | 2.01 MB | Main menu over the live battle |

## How the pictures are made

- **Screenshots** are the game as played: its own camera, lighting, effects
  and desktop or phone interface, no developer overlays. Campaign progress
  and the CONTINUE save are pretended (`--fake-progress`, `--fake-save`);
  nothing is written to the profile. Fog of war is lifted so the fight reads.
- **Key art** (capsules, hero, feature graphic, page background) is rendered
  in the engine at 3840 x 2160 (1800 x 2700 for the upright capsules) with the
  interface and health bars off, a free camera at a lower angle, a low evening
  sun, and the battle's fires and shell bursts turned up (`--cine`). It is art,
  not a screenshot, and is never used as one.
- `store_art.py` grades the key art (bloom, contrast, cool shadows and warm
  highlights), darkens and softens the area behind the logo so it stays
  legible, and draws the logo three times over size before scaling down.

Raw renders used: `ka_push` (header, main and small capsules, feature
graphic), `ka_wide` (library hero), `ka_vert` (vertical and library capsules),
`ka_bridge` (page background).
