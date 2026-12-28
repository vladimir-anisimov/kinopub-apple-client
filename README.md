# KinoWatch

**An unofficial kino.pub (kino.watch) client for iPhone, iPad, Apple TV and Mac.** Native SwiftUI, Liquid Glass, dark by design, without a single third-party runtime dependency.

![iOS](https://img.shields.io/badge/iOS%20%2F%20iPadOS-26-blue) ![tvOS](https://img.shields.io/badge/tvOS-26-blue) ![macOS](https://img.shields.io/badge/macOS-26-blue) ![Swift](https://img.shields.io/badge/SwiftUI-Liquid%20Glass-orange) ![Dependencies](https://img.shields.io/badge/runtime%20dependencies-0-brightgreen)

[Highlights](#highlights) · [Platforms](#platforms) · [Features](#features) · [Getting started](#getting-started) · [Architecture](#architecture) · [Testing](#testing) · [Privacy](#privacy-and-diagnostics)

> You need your own kino.pub account with an active subscription. The app hosts no content and is not affiliated with the service.

## Highlights

- **Big artwork first.** Home, Discover and title pages on iPhone, iPad and Apple TV follow the style of Apple's TV app: full-width banners, large cards, controls on glass.
- **Every voiceover, by name.** Tracks are listed by studio and kind («LostFilm · Многоголосый») instead of five identical «Russian» rows, the same way on every platform.
- **Continue Watching you control.** Remove a title and it stays removed on your other devices through iCloud. Start watching it again and it comes back.
- **Offline viewing.** Download movies and episodes on iPhone, iPad and Mac, choosing quality and audio.
- **Made for a flaky server.** Saved shelves, retries and clear error screens keep the app usable when the backend is slow.

## Platforms

| Platform | What is special about it |
|---|---|
| **iPhone** | Cards stretch into the title's page. The player works upright or on its side, with episodes in a sheet. Download progress shows as a Live Activity, as on iPad. |
| **iPad** | Larger artwork and cards, and an episodes panel beside the video. |
| **iPhone Duo** (foldable) | Layouts follow the screen in use, folded or open. |
| **Apple TV** | Laid out for the Siri Remote, with the system player, QR code sign-in, a Settings-style profile and a «Continue» Top Shelf. |
| **Mac** | A sidebar, a separate player window, keyboard shortcuts and a Settings window. It keeps its own, more compact look. |

The interface is available in Russian and English.

## Features

### Finding something to watch

- **Home** holds your own titles: what you are watching and new episodes of the shows you actually watch. The Mac also shows recommendations there.
- **Discover** has popular, new and trending titles, recommendations, collections and genres.
- **Catalog filters** narrow by type, year, genre, country and rating; results can be sorted.
- **Search** remembers recent queries.
- **Live TV** channels are available in an optional «TV» tab.

### Title page

- Kinopoisk, IMDb and kino.pub ratings, with facts and a full description
- Cast and crew, each with a filmography
- Seasons and episodes with watch marks, resume, and a random episode for shows
- Every available voiceover and subtitle language
- Trailers, similar titles, «Watch later» and bookmark folders

### Player

- Quality, audio track, subtitles and playback speed
- Autoplay of the next episode, and a sleep timer that can stop at the end of an episode
- AirPlay and Picture in Picture on supported devices
- Remembers the audio and subtitles you picked for a title
- On touch screens, double-tap to seek 10 seconds and hold for 2× speed

<details>
<summary><b>Mac keyboard shortcuts</b></summary>

| Key | Action |
|---|---|
| <kbd>Space</kbd> | Play or pause |
| <kbd>←</kbd> / <kbd>→</kbd> | Seek 10 seconds |
| <kbd>⇧</kbd> <kbd>←</kbd> / <kbd>→</kbd> | Seek 30 seconds |
| <kbd>⌘</kbd> <kbd>←</kbd> / <kbd>→</kbd> | Previous or next episode |
| <kbd>↑</kbd> / <kbd>↓</kbd> | Volume |
| <kbd>F</kbd> or <kbd>⌃</kbd> <kbd>⌘</kbd> <kbd>F</kbd> | Full screen |
| <kbd>E</kbd> | Episodes |
| <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>P</kbd> | Picture in Picture |
| <kbd>Esc</kbd> | Leave full screen |

</details>

### Library and downloads

- Bookmarks, with your folders, and downloads in one place
- Pause, resume and bulk delete, with storage usage always visible
- An optional Wi-Fi-only mode
- Downloads are not available on Apple TV

### Links

The app opens these links on every platform:

| Link | Opens |
|---|---|
| `kinopub://item/{id}` | The title's page |
| `kinopub://play/{id}?season={n}&episode={n}` | Playback, for a show from the given episode |

## Getting started

**You need** Xcode 27, a device or simulator running version 26 of its system or later, and a kino.pub account.

1. Clone the repository and open the project:

   ```sh
   git clone https://github.com/vladimir-anisimov/kinopub-apple-client.git
   cd kinopub-apple-client
   open KinoPubAppleClient.xcodeproj
   ```

2. Choose a scheme and press <kbd>⌘</kbd> <kbd>R</kbd>:

   | Scheme | Builds |
   |---|---|
   | `KinoPubAppleClient` | iPhone and iPad |
   | `KinoPubTV` | Apple TV, with the Top Shelf extension |
   | `KinoPubMac` | Mac |

3. Sign in by entering the code shown in the app at [kino.pub/device](https://kino.pub/device).

<details>
<summary><b>Installing on your own device</b></summary>

Signing is set up for the maintainer's team, so replace these with your own:

- the team and bundle identifiers of the targets, under **Signing & Capabilities**;
- for Apple TV, the App Group in `KinoPubTV.entitlements`, `KinoPubTopShelf.entitlements` and `FileTopShelfSnapshotStore.appGroup`. All three must match, or the Top Shelf stays empty.

Sharing removed titles between devices uses iCloud key-value storage. The provisioning profile must include iCloud; without that capability, drop the `ubiquity-kvstore-identifier` entitlement.

</details>

<details>
<summary><b>Building from the command line</b></summary>

These builds are unsigned, so they need no developer account:

```sh
xcodebuild build -project KinoPubAppleClient.xcodeproj -scheme KinoPubAppleClient \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
```

```sh
xcodebuild build -project KinoPubAppleClient.xcodeproj -scheme KinoPubTV \
  -destination 'generic/platform=tvOS' CODE_SIGNING_ALLOWED=NO
```

```sh
xcodebuild build -project KinoPubAppleClient.xcodeproj -scheme KinoPubMac \
  -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO
```

</details>

## Architecture

One codebase serves every device. Screens are shared, and what differs lives in two thin layers of `KinoPubUI`: `ChromeMetrics` holds the sizes and layout choices for each platform, and `PlatformAdapters` holds the behaviour. Screen bodies contain no platform checks.

```
KinoPubAppleClient/     The app: one folder per screen in Features/, navigation and session in States/
KinoPubTopShelf/        The Apple TV Top Shelf extension
Packages/
  KinoPubBackend/       kino.pub API: requests, models, services, retries
  KinoPubKit/           Downloads, offline playback, links, Top Shelf data
  KinoPubUI/            Shared components and platform layers, plus KinoPubPlayer for player logic
  KinoPubLogging/       Log categories, diagnostic journal, redaction of secrets
docs/                   Roadmap and design specifications
```

- **State:** `@Observable` models, with one `AppRoute` type for navigation in every tab.
- **Playback:** AVKit and AVFoundation. Downloads are HLS streams, played back through a small local server.
- **Language mode:** Swift 5, deployment target 26.0 on every platform.

The Xcode project, targets and packages still carry the original KinoPub name; KinoWatch is the name people see.

## Testing

Unit tests run in each package, with no simulator:

```sh
for package in KinoPubBackend KinoPubKit KinoPubUI KinoPubLogging; do
  swift test --package-path "Packages/$package" || break
done
```

UI tests have a target per platform: `KinoPubAppleClientUITests`, `KinoPubTVUITests` and `KinoPubMacUITests`. The Mac ones move the pointer and need the Accessibility and Screen Recording permissions. Snapshot tests are described in [snapshot-testing.md](docs/specs/snapshot-testing.md).

Debug builds accept launch arguments that make the app easy to try without an account or a healthy server:

| Argument | Effect |
|---|---|
| `-seedFixtures YES` | Sample data instead of an account |
| `-readOnlyAccount YES` | Never sends watch marks or bookmark changes |
| `-simulateHTTPStatus 500` | The server answers every request with this status |
| `-simulateOffline YES` | Behaves as if there were no network |

## Privacy and diagnostics

The app sends no analytics, and logs never leave the device on their own. It does tell kino.pub the device's name, model and system, so you can recognise it in your account's device list.

On iPhone and iPad, **Send logs** in the profile creates a text file that you choose where to share. It covers playback, network and on-screen errors; tokens are masked and stream addresses are cut down to the host.

## Contributing

Bug reports and pull requests are welcome. Before you start, read [CLAUDE.md](CLAUDE.md) for the project rules. In short:

- keep screens shared, and put platform differences in `ChromeMetrics` or `PlatformAdapters`;
- add no third-party runtime dependencies;
- run the tests you touched, and use `-readOnlyAccount YES` with a real account;
- never post tokens or sign-in codes in issues or logs.

## Credits

KinoWatch grew out of [iudovenko/kinopub-apple-client](https://github.com/iudovenko/kinopub-apple-client), which continues [leoru/kinopub-apple-client](https://github.com/leoru/kinopub-apple-client). Thanks to the authors of both.
