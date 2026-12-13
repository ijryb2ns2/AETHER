# AETHER for iPad — iOS (official account metadata stage)

Independent iOS project. **The Android project is untouched** — this folder is
additive only (`git status` shows `?? ios/`). No Gradle file, no Android module
was modified.

- **Stage:** official Google OAuth + YouTube Data API playlist metadata foundation.
  AETHER does not extract, download, or play YouTube audio. The user can open a
  returned playlist in the official YouTube Music app; native playback is still
  a separate phase. Existing artwork and demo tracks remain local fake data.
  The Library search and favorites operate on those demo tracks; favorites are
  stored only on-device. Lyrics use an honest unavailable state until a licensed
  lyrics source exists. Shuffle/repeat-one and the Video/Cast/Keep actions now
  respond, with Video handing off to YouTube Music search, Cast explaining its
  current limitation, and Keep saving a local favorite.
- **Style:** pure black, one glass, halftone — after `core/designsystem`
  (`Tokens.kt` / `Type.kt` / `ClockDial` / `DotMorph` ideas). The sidebar toggle
  lives beside the page title (no empty navigation-bar strip); the Listen masthead
  shows a live Pinyon Script clock below “Listen” and above its strapline with a.m./p.m.; the app hides the iPad status bar
  for an edge-to-edge canvas; the mini-player has no bright rim.
- **Layout (2b):** decided by *available size only*
  (`AETHERCore.NowPlayingLayout`), never by device model or a hard
  portrait/landscape flag. Narrow → cover top / controls bottom;
  wide-and-landscape-shaped → equal-size cover + playback deck; the queue/lyrics sidebar appears only when width ≥ 1100pt.
  Split-view and multitasking flow through the same rule.
- **License:** GPL-3.0 (repo root `LICENSE`). See "Licenses" below.

## Requirements

- macOS with Xcode 15+ (Swift 5.9, iOS 17 SDK)
- iPad (or iPad simulator) running iOS 17+
- For IPA signing: an Apple Developer account (paid, recommended) or a free
  personal Team (7-day expiry, max 3 apps)

> **Sandbox note:** this project was authored in a Linux sandbox without
> Xcode/Swift (the Swift toolchain download host is not allowlisted there).
> `scripts/validate.py` and `scripts/test-core.py` are the in-sandbox evidence
> (project integrity + core algorithm tests). The Xcode build itself must be
> run on macOS — commands below. Nothing here claims an Xcode build was run
> in the sandbox.

## Configure the official YouTube account connection

The Settings tab uses Google OAuth (authorization code + PKCE) and the official
YouTube Data API read-only scope to list the signed-in account's playlists and
load their visible video/song metadata on demand. Each item can be opened in
`music.youtube.com`. It stores only the refresh token in iOS Keychain; access
tokens stay in memory. This is metadata integration only—not a YouTube Music
audio/player API, and it may not include every personalized Music mix, liked
song collection, or item in a user's library.

Before sign-in can work, configure your own Google Cloud project:

1. Enable **YouTube Data API v3** and configure the OAuth consent screen. If the
   consent screen is in Testing, add the Google account used on the iPad as a
   test user.
2. Create an **iOS OAuth client** whose bundle ID is `app.aether.ios`.
3. In the app target's Debug and Release build settings, set
   `YOUTUBE_OAUTH_CLIENT_ID` to that client ID and
   `YOUTUBE_OAUTH_URL_SCHEME` to its reversed scheme
   (`com.googleusercontent.apps.` followed by the client ID prefix before
   `.apps.googleusercontent.com`). Rebuild the app after configuring these.

The OAuth client ID is a public app identifier, not a password. Never add a
Google client secret, user's password, access token, or refresh token to this
repository, CI, or chat. The unsigned CI artifact shows the connection sheet, but OAuth sign-in cannot
start until a client ID and URL scheme are configured for the build.

## Build & run (macOS)

```sh
cd ios
open AETHER-iOS.xcodeproj          # or: xcodebuild -list -project AETHER-iOS.xcodeproj
# Select an iPad simulator (e.g. iPad Pro 11-inch), Run (Cmd+R).
# Core logic tests (no Xcode UI needed):
swift test                          # uses Package.swift (AETHERCore only)
```

Command-line build (simulator):

```sh
xcodebuild -project AETHER-iOS.xcodeproj -scheme AETHER-iOS \
  -destination 'generic/platform=iOS Simulator' build
```

## iPad acceptance checklist (2b)

1. **Portrait full-screen** — cover on top, dial + controls below, no clipping.
2. **Landscape full-screen** — album art keeps its 2:3 portrait proportion and expands into unused vertical space; the transparent playback-control area shares its column width. Tap the sidebar icon in the player header to collapse/restore Up Next; the portrait artwork and control area gain more room when it is hidden. Queue/lyrics remains available as a sidebar only at widths ≥ 1100pt; medium-width windows use two roomy columns.
3. **Split-view 1/2 and 2/3** (drag the divider) — stays stacked, no overflow.
4. **Slide Over / multitasking widths** — grid columns adapt (1→4 by width); the title-row sidebar control toggles the NavigationSplitView sidebar.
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
   connect the iPad, enter your Apple ID into Sideloadly, and press Start.
   Sideloadly signs locally with your own Apple ID; the GitHub artifact itself
   is not signed and cannot be installed directly by iPadOS.
4. Enable Developer Mode and trust the developer profile on the iPad if iOS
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

4. Install on a physical iPad: Xcode → Window → Devices and Simulators →
   select the iPad → + → choose the `.ipa`; or Apple Configurator; or
   AltStore/Sideloadly for free-Team signing (re-sign every 7 days).
5. **Distributing the IPA to anyone else triggers GPL-3.0's source-offer
   duty:** include a link to this repo (corresponding source) wherever the
   IPA is shared. Private testing on your own iPad does not.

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
