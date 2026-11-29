# Launch: Google Play and Steam

Everything needed to put War Within Us on Google Play and Steam: what is
ready in this repository, what only the owner can do (accounts, money,
keys, legal), and the order to do it in. Written 2026-11-29; store rules
change every year, so re-check the dated facts before submitting.

## Blocking decisions (owner)

1. **Faction names and the setting.** The campaign is fictional (2031, the
   Black Soil, Colonel Kade, the Velno). The skirmish sides are named
   **NATO** and **USSR**, and the NATO side's badge is a star in a ring. Both
   stores review war games against their policies on real conflicts. Google
   Play's sensitive events policy names wars and armed conflicts; a "Black
   Soil" frontier province with a ceasefire line can read as today's war.
   Using a real alliance's name and a look-alike emblem also invites
   trademark trouble.
   *Recommendation:* rename the skirmish sides to fictional ones before
   submission (party names and colours live in `game/parties/parties.gd`
   as data, so it is a small change), and keep "NATO", "USSR" and "Russia"
   out of all store text (the drafts already do). Owner's call.
2. **Price.** Free, or paid (Play and Steam both support a one-off price;
   no in-app purchases exist). The listings say "No ads. No in-app
   purchases."; keep that true.
3. **Version for launch.** The project is at 0.3.6 (`game/project.godot`).
   Suggest 1.0.0 at the first public release.
4. **Developer name** shown on both stores (personal name or a studio name).

## What is ready

| Item | Where | State |
|---|---|---|
| Play listing text (title, short, full description, category, tags) | `store/play/listing.md` | Drafted, within limits |
| Play App content answers (ads, data safety, IARC, audience) | `store/play/app-content.md` | Drafted |
| Steam store page text, tags, system requirements, content survey | `store/steam/listing.md` | Drafted; system requirements are estimates to verify |
| Privacy policy | `store/privacy-policy.md`, `store/privacy-policy.html` | Drafted; needs a contact email, a date and a public URL |
| Store graphics and screenshots | `store/art/`, `store/screenshots/` | See `store/art/README.md` |
| Release builds (Play AAB, Windows, Linux) and signing scripts | `tools/build_release.sh`, `tools/make_upload_key.sh`, `game/export_presets.cfg` | See "Builds" below |
| Steam upload scripts | `steam/` | Templates; need your AppID and depot IDs |
| Credits and licences screen (Godot MIT notice, OFL fonts, CC0 textures) | Settings > Credits and licences | Built |
| Battery and heat: 30 fps on phones by default, smooth 60 optional | Settings > Smooth 60 fps | Built |

## Owner actions, in order

### Google Play

1. **Developer account** at play.google.com/console ($25 one-off, identity
   verification). A *personal* account created after November 2023 must run
   a **closed test with at least 12 testers for 14 days** before it can
   apply for production. An *organisation* account (needs a D-U-N-S number)
   does not. Start this early: it is the longest wait.
2. **Upload key.** Run `bash tools/make_upload_key.sh <path outside the repo>` once (see Builds) and keep the
   keystore and password somewhere safe outside the repo (a password
   manager). Turn on Play App Signing when creating the app (the default);
   Google then holds the real signing key, and a lost upload key can be
   reset through support.
3. **Build:** set the signing variables the script prints, then
   `bash tools/build_release.sh android` gives `build/war-within-us-release.aab`.
   Every upload needs a higher version code.
4. **Create the app** in Play Console: name, default language English,
   game, free or paid.
5. **App content:** fill every section from `store/play/app-content.md`
   (privacy policy URL, ads: no, data safety: no data collected, IARC
   questionnaire, target audience 13+).
6. **Store listing:** paste `store/play/listing.md`; upload the icon,
   feature graphic and screenshots from `store/art/play/`.
7. **Testing:** internal test first (instant, up to 100 testers) to check
   the Play-signed build on your phone; then the closed test (12+ testers,
   14 days) if your account needs it; then production. First review usually
   takes from a few days up to a week or more.
8. Fact checked today: new apps and updates must target **Android 16 (API
   36)**; the release preset does.

### Steam

1. **Steamworks account** at partner.steamgames.com: identity, tax and bank
   forms, then the **app credit fee ($100 per game, recouped after $1,000
   gross)**. Valve requires **30 days** between paying the fee and the
   release date.
2. **Store page:** paste `store/steam/listing.md`; upload the capsules,
   library assets and at least 5 screenshots from `store/art/steam/` and
   `store/screenshots/steam/`. A trailer is strongly recommended (not made).
   Submit the page for review (a few days). It must be visible as
   **Coming Soon for at least 2 weeks** before release.
3. **Builds:** `bash tools/build_release.sh windows linux` (or `all`), then
   upload with SteamPipe following `steam/README.md` (fill in the AppID and
   depot IDs Steamworks assigns). Set the default branch, then **submit the
   build for review** (a few days).
4. **Steam Cloud (optional):** Auto-Cloud on the save folder listed in
   `steam/listing.md`.
5. **Release:** after both reviews pass and the 2-week Coming Soon period
   has run, press release.

## Before either submission: test pass

- A full campaign run on Recruit on a phone and on a Windows PC, plus one
  skirmish on each difficulty. No crash, no stuck mission.
- A low-end PC check against the minimum system requirements.
- The phone's frame rate and temperature with the 30 fps cap (debug builds
  print a PERF line every 3 s; `adb logcat -s godot`). A one-minute
  benchmark is built in: see "Performance" in `PLAN.md`.
- If possible, a second, older Android phone. The release preset adds
  32-bit ARM so older phones can install it, but nothing has been tested
  on anything except the Galaxy A55.

## Builds

All commands from the repo root in PowerShell (they run through Git Bash).

| What | Command | Output |
|---|---|---|
| Your upload key (once) | `bash tools/make_upload_key.sh "$env:USERPROFILE\keys\war-within-us-upload.jks"` | The keystore outside the repo, plus the lines that set the three `GODOT_ANDROID_KEYSTORE_RELEASE_*` variables |
| Play bundle | `bash tools/build_release.sh android --bump` | `build/war-within-us-release.aab` (about 124 MB; Play estimates a 104 MB download per phone) |
| Windows | `bash tools/build_release.sh windows` | `build/windows/WarWithinUs.exe` (one file, about 179 MB) |
| Linux / Steam Deck | `bash tools/build_release.sh linux` | `build/linux/WarWithinUs.x86_64` (about 145 MB) |
| Phone test build (unchanged) | `bash tools/build_android.sh` | `build/war-within-us-debug.apk` |

- The version name comes from `config/version` in `game/project.godot`; the
  Play version code from `tools/android_version_code` (`--bump` raises it;
  every Play upload needs a higher one).
- `build/THROWAWAY-KEY-DO-NOT-UPLOAD.aab` only proved the pipeline. It is
  signed with a throwaway test key. **Never upload it**: Play would adopt
  that key as your upload key.
- Release bundle, as checked from the built file: target SDK 36, minimum
  SDK 29 (Android 10), 64-bit and 32-bit ARM, Vulkan not required (phones
  without it fall back to OpenGL, which was checked to render correctly),
  one permission (vibration), no internet access, backups off.
- Desktop builds start full screen; F11, Alt+Enter or Settings > Full screen
  switch to a window. Saves go to `%APPDATA%\War Within Us\` on Windows and
  `~/.local/share/War Within Us/` on Linux (the Steam Cloud paths).
- Steam upload: `steam/README.md` (fill in `APPID_HERE`,
  `WINDOWS_DEPOT_HERE`, `LINUX_DEPOT_HERE`).

## Smaller decisions (owner)

- **Oldest Android supported.** Now Android 10 (minimum SDK 29, Godot's
  default for Vulkan). Android 7 to 9 phones could be added (minimum SDK
  24), but their Vulkan drivers are often poor and the OpenGL fallback
  covers only some of them. Recommendation: stay at Android 10.
- **Linux depot.** Built but never run on a real GPU or a Steam Deck. Either
  test it before publishing a Linux depot, or ship Windows only (Steam Deck
  then runs the Windows build through Proton).
