# Steam upload (SteamPipe)

Templates for uploading the Windows and Linux (Steam Deck) builds with
steamcmd. Nothing here talks to Steam until you run the upload command
yourself. All commands are PowerShell, run from the repo root.

| File | What it is |
| --- | --- |
| `app_build.vdf` | The app build: app ID, the two depots, where logs go (`steam/output/`, ignored by git) |
| `depot_windows.vdf` | Windows depot: everything in `build/windows/` |
| `depot_linux.vdf` | Linux depot: everything in `build/linux/` |

## Once: fill in the IDs

In Steamworks, App Admin > SteamPipe > Depots, note the app ID and make two
depots (Steamworks usually creates the first one as app ID + 1):

- a Windows depot, Operating System "Windows", 64-bit;
- a Linux depot, Operating System "Linux + SteamOS".

Replace the placeholders (`APPID_HERE`, `WINDOWS_DEPOT_HERE`,
`LINUX_DEPOT_HERE`) in the three .vdf files with those numbers:

```powershell
$app = 1234560; $win = 1234561; $lin = 1234562   # your numbers
Get-ChildItem steam\*.vdf | ForEach-Object {
  (Get-Content $_ -Raw) -replace 'APPID_HERE', $app -replace 'WINDOWS_DEPOT_HERE', $win -replace 'LINUX_DEPOT_HERE', $lin |
    Set-Content $_ -NoNewline -Encoding ascii
}
```

Then, still in Steamworks:

- **Installation > General > Launch Options**: one for Windows, executable
  `WarWithinUs.exe`, OS Windows; one for Linux, executable
  `WarWithinUs.x86_64`, OS Linux + SteamOS.
- **Installation > Linux Runtime**: Steam Linux Runtime 3.0 (sniper).
- **Steam Cloud > Auto-Cloud** (optional, keeps progress across PCs): byte
  quota 10 MB, 10 files. Root `WinAppDataRoaming`, subdirectory
  `War Within Us`, patterns `profile.cfg`, `autosave.save` and
  `autosave.save.meta` (one row each, not `*`: the same folder also holds
  Godot's logs and shader cache). Add a root override for Linux:
  `WinAppDataRoaming` becomes `LinuxXdgDataHome` (the game keeps its files in
  `~/.local/share/War Within Us/` on Linux and on the Deck).
- Publish the changes (Publish tab) so the depots and launch options exist.

## Once: get steamcmd

```powershell
New-Item -ItemType Directory -Force "$env:USERPROFILE\steamcmd" | Out-Null
Invoke-WebRequest https://steamcdn-a.akamaihd.net/client/installer/steamcmd.zip -OutFile "$env:USERPROFILE\steamcmd\steamcmd.zip"
Expand-Archive "$env:USERPROFILE\steamcmd\steamcmd.zip" -DestinationPath "$env:USERPROFILE\steamcmd" -Force
& "$env:USERPROFILE\steamcmd\steamcmd.exe" +quit   # updates itself on first run
```

Valve recommends a separate Steam account for uploads, with only the
"Edit App Metadata" and "Publish App Changes To Steam" permissions for this
app. The first login asks for a Steam Guard code; steamcmd remembers the
machine afterwards.

## Each release: build, then upload

```powershell
bash tools/build_release.sh windows
bash tools/build_release.sh linux
$version = (Select-String -Path game\project.godot -Pattern '^config/version="(.*)"').Matches[0].Groups[1].Value
& "$env:USERPROFILE\steamcmd\steamcmd.exe" +login YOUR_BUILD_ACCOUNT +run_app_build -desc "War Within Us $version" "$PWD\steam\app_build.vdf" +quit
```

steamcmd asks for the account's password (and Steam Guard code the first
time). To check what would be uploaded without uploading, set `"Preview" "1"`
in `app_build.vdf` for one run.

The upload does not reach players by itself: in Steamworks, SteamPipe >
Builds, pick the new build and set it live on a branch (`default` is what
players get; a private `beta` branch is a good place to try it first, from
your own Steam library on Windows and on a Deck).

## Notes

- **Linux executable bit.** Uploaded from Windows, files carry no Unix
  permissions. The Steam client marks the launch option's executable as
  runnable, so `WarWithinUs.x86_64` starts; check it once on a Deck or Linux
  PC from the beta branch. If it does not, upload the Linux depot from Linux
  or WSL instead.
- **Steam Deck.** The game runs full screen at 1280x800. The Deck's trackpad
  and triggers act as the mouse with the default "Gamepad with mouse
  trackpad" layout; set that as the recommended controller configuration
  (Steam Input) for the app.
- **Full screen.** Exported desktop builds start full screen; F11 or
  Alt+Enter, or Settings > Full screen, switch to a maximized window. The
  choice is remembered.
- **Saves.** Windows: `%APPDATA%\War Within Us\` (profile.cfg, autosave.save,
  autosave.save.meta). Linux and Deck: `~/.local/share/War Within Us/`.
- **Steamworks features.** The builds do not use the Steamworks API, so there
  is no overlay hook beyond what Steam injects by itself, and no achievements,
  stats or rich presence. Adding those would need the GodotSteam addon
  (https://godotsteam.com), which is optional and not added; Auto-Cloud above
  works without it.
