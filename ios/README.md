# AETHER for iPhone & iPad — iOS (fake-data UI stage)

Independent iOS project. **The Android project is untouched** — this folder is
additive only (`git status` shows `?? ios/`). No Gradle file, no Android module
was modified. The Xcode target is **universal** (`TARGETED_DEVICE_FAMILY = "1,2"`):
one unsigned IPA installs on both iPhone and iPad.

- **Stage:** the demo library is still there for a first look without an account, and
  signing in adds the real thing: your YouTube Music home, search, your playlists, and
  the songs themselves played directly in AETHER through `AVPlayer` (audio, and the
  synchronised pictures behind the Video button). No downloads/offline yet, no Cast,
  and the extra playback toggles in Settings are stored but do not change behaviour
  yet except Timed lyrics and Lyrics layout.
- **Style:** pure black, one glass, halftone — after `core/designsystem`
  (`Tokens.kt` / `Type.kt` / `ClockDial` / `DotMorph` ideas). The sidebar toggle
  lives beside the page title (no empty navigation-bar strip); the Listen masthead
  shows a live Pinyon Script clock below “Listen” and above its strapline with a.m./p.m.; the app hides the iPad status bar
  for an edge-to-edge canvas; the mini-player has no bright rim.
- **Interface (iPhone + iPad, one binary):** the shell is chosen by available
  width only (`AETHERCore.ShellLayout`, mirroring SwiftUI's size class):
  - **iPhone / compact width** (also Slide Over and narrow split view): a bottom
    glass tab bar (Listen · Library · About) like the Android rooms, with the
    mini player sitting above it; no sidebar toggle; content clears the bar.
    The top safe area stays reserved so nothing sits under the sensor housing.
    iPhone is portrait-only (as on Android); iPad keeps all four orientations.
  - **iPad / regular width** (full screen and wide split view): the existing
    `NavigationSplitView` sidebar + detail, unchanged, with the in-header toggle.
  - Grids adapt by content width (`GridLayout.albumColumns` / `libraryColumns`):
    Listen shows 2 album columns on iPhone (1 on iPhone SE), 3 on iPad portrait,
    4 on iPad landscape; Library rows are one column on iPhone, two on iPad portrait+.
- **Layout (2b):** decided by *available size only*
  (`AETHERCore.NowPlayingLayout`), never by device model or a hard
  portrait/landscape flag. Narrow → cover top / controls bottom;
  compact widths (iPhone, < 500pt) use the compact stacked tuning
  (`NowPlayingLayout.stackedMetrics`: smaller print, shorter dial, tighter
  spacing) so dial and controls fit one phone screen; iPad portrait keeps the
  larger print. Wide-and-landscape-shaped → equal-size cover + playback deck;
  the queue/lyrics sidebar appears only when width ≥ 1100pt.
  Split-view, multitasking and both devices flow through the same rule.
- **License:** GPL-3.0 (repo root `LICENSE`). See "Licenses" below.

## Requirements

- macOS with Xcode 15+ (Swift 5.9, iOS 17 SDK)
- iPhone or iPad (or simulator) running iOS 17+
- For IPA signing: an Apple Developer account (paid, recommended) or a free
  personal Team (7-day expiry, max 3 apps)

> **Sandbox note:** this project was authored in a Linux sandbox without
> Xcode/Swift (the Swift toolchain download host is not allowlisted there).
> `scripts/validate.py` and `scripts/test-core.py` are the in-sandbox evidence
> (project integrity + core algorithm tests). The Xcode build itself must be
> run on macOS — commands below. Nothing here claims an Xcode build was run
> in the sandbox.

## Build & run (macOS)

```sh
cd ios
open AETHER-iOS.xcodeproj          # or: xcodebuild -list -project AETHER-iOS.xcodeproj
# Select an iPhone or iPad simulator (e.g. iPhone 15, iPad Pro 11-inch), Run (Cmd+R).
# Core logic tests (no Xcode UI needed):
swift test                          # uses Package.swift (AETHERCore only)
```

Command-line build (simulator):

```sh
xcodebuild -project AETHER-iOS.xcodeproj -scheme AETHER-iOS \
  -destination 'generic/platform=iOS Simulator' build
```

## Pages (album, playlist, artist)

A tile that stands for something the catalogue can open — an album, a playlist, an
artist — opens its own page (`Sources/AETHER/Views/CollectionPageView.swift`,
`ArtistPageView.swift`) over the room it was opened from, via
`Services/MusicRouter.swift`:

- **Album / playlist** — art, title, artist or owner line, the service's own length
  line ("9 songs • 43 minutes"), description, Play and Shuffle, and every song in the
  service's order with a per-song menu (play from here, add to a playlist, and — in a
  playlist of your own — remove it again). `Load more songs` follows the page's
  continuation. A song plays with the rest of the page as Up Next.
- **Artist** — face, monthly audience, subscribers, description, Play and Shuffle over
  the top songs, then every shelf the service sent (Top songs, Albums, Singles & EPs,
  Videos, Featured on, Fans might also like). A tile inside a shelf pushes the album or
  playlist it stands for, so pages stack.
- Long-press a Listen tile for **Play all**, the old one-tap behaviour.
- Settings' playlist rows carry an open-page control (`↗`) beside the inline expander.

## What the Android app does, and what this port does with it

Brought across in 3.5.0 (or earlier), working in this build:

| Android | iOS |
| --- | --- |
| YouTube Music home, chips, shelves | Listen, with the listener's own home |
| Search, with the service's filters and suggestions | Library's field: All / Songs / Albums / Artists / Playlists, suggestions while typing |
| Library tabs (playlists, albums, artists, liked songs) | Library's shelf switcher; tiles open their pages |
| Album / artist pages, track menus | Pages since 3.4.0; menus carry Play next, Add to queue, Add to playlist, Like in YouTube Music, Remove from playlist |
| Play next / add to queue / queue editing | Player queue: `playNext`, `addToQueue`, `removeFromQueue`; Up Next rows have the menu |
| Sleep timer | Now Playing's menu: 15–90 minutes, or after this song, with the countdown in the status line |
| Crossfade / Automix preferences | Stored, not applied (see below) |
| Equaliser | Seven tunings, drawn and applied; songs on the phone only (see below) |
| Lyrics: Verse / Constellations / Line, Romanise, Latin first | All three layouts and both romanise settings |
| Data saver | Asks the service for the smaller stream (`efficient`) |
| Sleep timer, haptics, reduce motion | Haptics on the transport; Reduce motion stops page transitions travelling |
| Output route | The system route button in Now Playing (AirPlay, Bluetooth, wired) |
| Downloads / offline (KeptFiles, Downloads) | Keep offline from any song menu; the file plays with no network (`Player/DeviceLibrary.swift`) |
| Local files (OnThisPhone, MusicFolders) | Library → On phone: Import files copies them in and reads their tags; Downloads holds what was kept |
| History | Library → History, from the account's own history |
| Start radio (Station) | On any song: Start radio, the service's list round it |
| Crossfade | Settings → Sound → Crossfade (2–12 s): the next song resolves ahead and sounds under the end of this one, then takes over where it has reached. Songs through the equaliser do not blend |
| Equaliser (Equaliser.kt, EqMath, EqTunings) | Settings → Equaliser: the same seven tunings and the same RBJ filter arithmetic, drawn and applied; shapes songs on the phone (see below) |
| Listening statistics (Profile) | Settings → Listening: songs played, minutes, today, most heard artists — on this phone, no analytics |
| Song cards ("metal you can send") | Now Playing → Share a card: the song engraved at story size, as an image |
| Transfer out (M3U8 / CSV) | Settings → Transfer → Export a playlist, then the system share sheet |
| Transfer in (M3U / M3U8 / CSV) | Settings → Transfer → Import a playlist file: each song is found in YouTube Music and the result is saved as a playlist |
| Cast (Google Cast) | Not available; the Cast button says so |
| Automix, sources/addons, widget | Not ported (see below) |

Not portable as things stand, with the reason:

- **Equaliser while streaming** — the seven tunings are real, applied through `AVAudioEngine` and
  `AVAudioUnitEQ`, and drawn from the same filter arithmetic the engine is given. They reach songs
  that are files on the phone (kept or imported). `AVPlayer`, which plays the service's streams,
  exposes no sample tap, so a streaming song plays as the service sends it; Settings says that
  rather than offering a switch that does nothing.
- **Automix** — needs the on-device tempo/beat/phrase analysis the Android player runs.
- **Cast** — needs the Google Cast SDK and its receiver registration; the app builds with SwiftPM
  only and no third-party binaries.
- **Widget** — a WidgetKit extension is a second target (its own Info.plist, entitlements and
  shared container); it is a project-shape change rather than a screen, and is not done here.
- **Sources / add-ons** — an add-on protocol client is not ported; AETHER reads YouTube Music,
  songs kept on the phone and files you import, and nothing else.
- **Automix** — needs the on-device tempo/beat/phrase analysis the Android player runs; the
  Settings row says so and is not offered.

## iPhone acceptance checklist

1. **Portrait full-screen** — bottom glass tab bar (Listen · Library · About) with the mini player above it; Listen shows 2 album columns (1 on iPhone SE); nothing scrolls under the tab bar or the sensor housing.
2. **Now Playing** — compact stacked layout: print, title, dial and transport fit one screen; the queue/lyrics sidebar is not shown (wide layouts only).
3. **Library / About** — one-column rows; no sidebar toggle (the tab bar is the navigation); About scrolls clear of the tab bar.
4. **Rotation** — iPhone stays portrait (Info.plist `UISupportedInterfaceOrientations~iphone`).

## iPad acceptance checklist (2b)

1. **Portrait full-screen** — cover on top, dial + controls below, no clipping.
2. **Landscape full-screen** — album art keeps its 2:3 portrait proportion and expands into unused vertical space; the transparent playback-control area shares its column width. Tap the sidebar icon in the player header to collapse/restore Up Next; the portrait artwork and control area gain more room when it is hidden. Queue/lyrics remains available as a sidebar only at widths ≥ 1100pt; medium-width windows use two roomy columns.
3. **Split-view 1/2 and 2/3** (drag the divider) — stays stacked, no overflow.
4. **Slide Over / multitasking widths** — grid columns adapt (1→4 by width). A narrow (compact-width) iPad window switches to the same bottom glass tab bar as iPhone; a regular-width iPad window keeps the NavigationSplitView sidebar with the title-row toggle.
5. Rotate the iPad — layout follows *size*, so a narrow landscape window
   correctly stays stacked instead of clipping into columns.

Layout rules (`Sources/AETHERCore/Layout.swift`):
- `columns` iff `width >= 700 && width > height && height >= 600`.
- Queue/lyrics sidebar iff columns mode and `width >= 1100`; otherwise album and playback deck get equal-width columns. The portrait artwork grows into the unused lower space; playback controls and Lyrics/Video/Cast/Keep sit lower, with the secondary-action row near the artwork's bottom edge. Controls stay on the black canvas with no contrasting grey panel or button fills.

## Build an unsigned IPA on GitHub, then install with Sideloadly

The workflow at `.github/workflows/ios-ipa.yml` builds on a GitHub macOS
runner without an Apple certificate, and packages an **unsigned** device IPA.
No Apple credentials are stored in GitHub. Once the workflow is enabled on the
repository and this branch is pushed:

1. Open the repository's **Actions → iOS IPA → Run workflow** (or wait for the
automatic build after an `ios/**` change).
2. When the run succeeds, open it and download the **AETHER-iOS-unsigned**
   artifact. This artifact is the `.ipa` (GitHub may download it inside a ZIP).
3. On your computer, extract `AETHER-iOS.ipa`, open Sideloadly, select the IPA,
   connect the iPhone or iPad, enter your Apple ID into Sideloadly, and press Start.
   Sideloadly signs locally with your own Apple ID; the GitHub artifact itself
   is not signed and cannot be installed directly by iOS/iPadOS.
4. Enable Developer Mode and trust the developer profile on the device if iOS
   prompts. A free Apple ID signature typically expires after 7 days; then
   sideload again.

A versioned GitHub Release can also be created by pushing an `ios-v*` tag after
a successful workflow configuration. The workflow attaches the same unsigned
IPA to that release. Do not put Apple ID passwords, certificates, or private
keys in this repository or workflow.

## Produce a signed IPA manually (optional)

If you prefer Xcode-managed signing instead of Sideloadly, on macOS:

1. In Xcode: select your Team (Signing & Capabilities, bundle
   `app.aether.ios` — distinct from Android's `app.aether`).
2. Set `ExportOptions.plist`: replace `YOUR_TEAM_ID` and the provisioning
   profile name, choose `method` (`development` for sideload,
   `app-store` only with legal advice — GPL-3.0 and the App Store's terms
   conflict; sideload/TestFlight-style distribution is recommended).
3. Archive:

```sh
xcodebuild -project AETHER-iOS.xcodeproj -scheme AETHER-iOS \
  -configuration Release -archivePath build/AETHER.xcarchive archive
xcodebuild -exportArchive -archivePath build/AETHER.xcarchive \
  -exportOptionsPlist ExportOptions.plist -exportPath build/ipa
# → build/ipa/AETHER-iOS.ipa
```

4. Install on a physical iPhone or iPad: Xcode → Window → Devices and Simulators →
   select the device → + → choose the `.ipa`; or Apple Configurator; or
   AltStore/Sideloadly for free-Team signing (re-sign every 7 days).
5. **Distributing the IPA to anyone else triggers GPL-3.0's source-offer
   duty:** include a link to this repo (corresponding source) wherever the
   IPA is shared. Private testing on your own device does not.

## Structure

```
ios/
  AETHER-iOS.xcodeproj/     Xcode project (regenerate: scripts/generate-xcodeproj.py)
  Package.swift             SwiftPM: AETHERCore only, for `swift test`
  ExportOptions.plist       IPA export (edit team/profile before use)
  Sources/
    AETHERCore/             Pure Foundation logic (Track, FakeLibrary, Layout,
                            EqMath, Halftone, PlaybackState) — no SwiftUI
    AETHER/                 SwiftUI app (DesignSystem, Views, Player, Resources)
  Tests/AETHERCoreTests/    XCTest for the core (same cases as scripts/test-core.py)
  scripts/
    validate.py             Project integrity checks (runs anywhere)
    test-core.py            Core algorithm tests (Python reference implementation)
    generate-xcodeproj.py   Regenerates the .xcodeproj from the file tree
```

## Licenses

- **GPL-3.0** — AETHER and this port. Keep repo-root `LICENSE`; preserve
  file headers; provide corresponding source when conveying the IPA.
- **OFL 1.1** — bundled fonts (Pinyon Script, EB Garamond, Montserrat,
  JetBrains Mono, Cormorant Garamond, Tinos): `third_party/licenses/OFL-*.txt`.
- **Wikimedia (CC BY-SA / CC0 / PD)** — statue photographs in Assets:
  attribution in `third_party/STATUE_PHOTOS.md` and in the app's About screen.
- **MIT / Apache-2.0** — Phosphor Icons, Kyant Backdrop, AutoEq etc.:
  `third_party/NOTICES.md`. No such code is copied into this stage beyond
  fonts/photographs above.
- **Not in this stage:** AGPL Automix, Media3, ONNX, Cast, YouTube Music —
  none are ported, so their terms are not triggered by this fake-data build.
