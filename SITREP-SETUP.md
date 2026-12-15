# MeshCore Teams: local setup

This is a fork of [MeshCore One](https://github.com/Avi0n/MeshCoreOne) (GPL-3.0) that adds
SitRepMapper-style situation reports. Work happens on feature branches; `main` tracks upstream.

## One-time Mac setup

1. Install the latest **Xcode** from the Mac App Store, open it once, and let it install components.
2. Install Homebrew from <https://brew.sh> if you don't have it, then:
   ```bash
   brew install xcodegen swiftgen
   ```
3. In Xcode → Settings → Accounts, sign in with your Apple ID (a free account works for
   installing on your own iPhone; builds expire after 7 days and must be re-run).

## Build and run

The Makefile needs GNU Make 3.82+, but macOS ships 3.81, so run its steps directly:

```bash
cd ~/Documents/MeshCoreOne
[ -f dev.yml ] || printf 'settings:\n  base:\n    DEVELOPMENT_TEAM: ""\n' > dev.yml
xcodegen generate    # creates MC1.xcodeproj (re-run after pulling changes to project.yml)
open MC1.xcodeproj
```

Open **MC1.xcodeproj**, not the folder. Opening the folder gives a "Files" sidebar with no
runnable scheme. Requires Xcode with the **iOS 27.1 SDK or newer**; older Xcode fails in
`MapToolboxPlacement.swift` with "cannot infer key path type".

In Xcode:

1. Select the **MC1** project → **MC1** target → **Signing & Capabilities**, and choose your
   team (your name, "Personal Team"). Do the same for the **MC1Widgets** target.
   To avoid redoing this after each `xcodegen generate`, put your team ID in `dev.yml`:
   ```yaml
   settings:
     base:
       DEVELOPMENT_TEAM: "ABCDE12345"
   ```
2. Make sure the scheme (left of the destination) says **MC1**. Plug in your iPhone, pick it
   (the **arm64** entry) as the run destination, and press **Run** (⌘R).
   First time only: on the iPhone, enable Settings → Privacy & Security → Developer Mode,
   and trust your developer certificate under Settings → General → VPN & Device Management.

Debug builds use the bundle ID `io.sitrepmesh.dev.app` so they install alongside the
App Store version of MeshCore One.

## Running the tests

In Xcode: Product → Test (⌘U), or just the new tests:
`MC1Tests/Services/StateMapAreasTests.swift` → click the diamond next to the struct.

## What's been added

- **Download a State** (Settings → Maps → Offline Maps → + → Download a State):
  pick a US state, Canadian province or Australian state and it downloads the whole area at
  the most detail that fits the map provider's 3,000-tile limit (zoom 11 for most US states,
  ~25–70 MB). State boxes come from Natural Earth admin-1 boundaries; see
  `MC1/Services/StateMapAreas.swift`.
- **#sitrep channel** (`MC1/State/AppState+SitRepChannel.swift`): after connecting, the app
  joins the public `#sitrep` hashtag channel in the first free slot, once per radio. Leaving
  the channel afterwards is respected. The name lives in `SitRep.channelName`.
- **SitRep composer** (`MC1/Views/Chats/SitRep/`): in the #sitrep chat, the clipboard button
  builds an F!309 Map Pin or F!104 Check-in from pickers, fills the grid square from GPS and
  sends it in the SitRepMapper/JS8Spotter MCForms format, e.g.
  `F!309 153422 DS[GRASS FIRE] GR[DM79MR] #LLRP`.
- **SitRep channels** (`MC1/State/SitRepChannelSettings.swift`): channel info has a
  "Show SitReps on Map" switch. #sitrep is on by default; turn it on for a private or other
  channel to map its reports and get the composer there too.
- **SitReps on the map** (`MC1/Views/Map/SitRep/`): reports in SitRep channels appear as pins with a
  dashed grid-square outline, colored by severity (map pins) or status (check-ins). Tap for
  details. Expired reports drop off; a station's newer report replaces its older one.
- **Format core** (`MC1Services/Sources/MC1Services/SitRep/`): MCForm definitions, parser and
  encoder, datecodes and Maidenhead grids, with tests in `MC1ServicesTests/SitRepTests.swift`.

- **Team tracking** (`MC1/State/TeamTracker.swift`, `TeamPositionCodec.swift`,
  `MC1/Views/Settings/TeamTrackingSettingsView.swift`, `MC1/Views/Map/Team/`):
  Settings → Team Tracking. Pick or create a private team channel and share its QR code.
  This phone's GPS position goes out on it as `P1 lat lon …` lines after moving the chosen
  distance, no more often than the chosen interval, with an optional resend while still.
  Teammates appear on the map (gray after 15 minutes, gone after a day). The earlier iTAK
  bridge lives on the `feature/itak` branch.

After pulling changes that add files, run `xcodegen generate` again so Xcode sees them.
