# Developing BB Tracker

How to build, test and release BB Tracker. The project's internal name is **BBTracker**: you will see it in module, target and script names. Rules for AI agents are in [AGENTS.md](../AGENTS.md) (in Russian); where the profit formula comes from is in [profit-model.md](profit-model.md).

- macOS 13+, universal (Apple Silicon + Intel), about 2 MB, Swift 6 + SwiftUI, no third-party libraries.
- iPhone app: iOS 17+, shares the logic (`BBTrackerCore`) and UI pieces (`BBTrackerUI`) with the Mac app.
- Passwords are stored in the Keychain; access tokens live only in memory.
- History (by day and by month) is stored in SQLite: `~/Library/Application Support/com.turretlabs.bbtracker/history.sqlite` on the Mac, the app's own container on iPhone.
- The bundle id is `com.turretlabs.bbtracker` (Mac and iPhone).

## Build and run

```bash
./scripts/install.sh
```

Builds `build/BB Tracker.app` (universal; signed with the local "BBTracker Local Signing" certificate if it is in your Keychain (an older "BBBar Local Signing" also works), ad-hoc otherwise), quits the running copy, installs the app to `/Applications` and launches it. A copy installed under the old name (`/Applications/BBBar.app`) is removed.

Build only, without installing: `./scripts/build-app.sh` (set the version with `VERSION=1.2.3`, default 0.1.0). Works with Xcode or with the Command Line Tools alone.

On first launch the app adds itself to login items (you can turn this off in Settings). Then: ⚙︎ → **Add point**. A point is saved only after a successful sign-in.

In Xcode: `open Package.swift`, the `BBTracker` scheme runs the app, ⌘U runs the tests.

## Test data

A mode without real logins, with test points. It does not touch your settings or passwords:

```bash
BBTRACKER_MOCK=1 ".build/debug/BBTracker"
```

- `BBTRACKER_MOCK_COUNT=4`: number of points (default 3);
- `BBTRACKER_MOCK_DAY=31`: day of the current month for test data (monthly revenue grows towards the end of the month);
- `BBTRACKER_ANALYTICS_PERIOD=thisYear`: the period the analytics window opens with (`today`, `last7Days`, `last30Days`, `thisMonth`, `lastMonth`, `thisYear`, `allTime`); test data comes with 14 months of history;
- `BBTRACKER_LANGUAGE=en|ru`: interface language;
- `BBTRACKER_SNAPSHOT=/tmp/menu.png`: render the menu bar panel to PNG and quit (`BBTRACKER_SNAPSHOT_VIEW=main` renders the app window, `analytics` the analytics window, `menubar` the menu bar label in dark and light);
- `BBTRACKER_OPEN_WINDOW=main|analytics|settings`: open a window at launch.
- iPhone only: `BBTRACKER_SNAPSHOT_VIEW=widgets` shows the widgets (small, medium and the Lock Screen ring) on a Home Screen-like background, `analytics` opens the analytics screen (for screenshots).

`./scripts/screenshots.sh` regenerates the README images in `docs/images`: the app window and the analytics window in light and dark mode, the menu bar panel, the iPhone screen, iPhone analytics and the iPhone widgets, in English and Russian. Test data is taken on the 23rd of the current month, so the forecast is visible. The window is captured with `screencapture`, so your terminal needs the Screen Recording permission. The iPhone screen is captured in the simulator (`SIMULATOR`, default iPhone 17 Pro; `SKIP_IPHONE=1` skips it).

## Tests

```bash
./scripts/test-all.sh
```

Runs everything: macOS, the package in the iOS simulator and the iPhone app (`mac`, `ios`, `phone` run them separately). Logic only: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` (needs Xcode: the tests use Swift Testing).

The tests cover `BBTrackerCore`: the profit formula and cents, the money color scale, the threshold bar, number formatting, parsing of the server's widgets, ECB exchange rates, currency conversion, the API client against a local stub server (sign-in variants, token refresh), points and passwords (memory and Keychain), refresh logic (totals, rejected sign-in, last good snapshot, coefficient changes), the history and its SQLite database, analytics periods and charts, the month-end forecast with Czech and Slovak public holidays, and languages.

A stress test (leaks, memory, speed) against a local fake server is described in [AGENTS.md](../AGENTS.md).

## iPhone

The iPhone app with its widget lives in `iOS/BBTracker.xcodeproj`, target and scheme `BBTrackerPhone`.

```bash
./scripts/install-ios.sh
```

Builds the app and installs it on a connected iPhone. You need an Apple ID in Xcode → Settings → Accounts. With a free Apple ID the app works for 7 days, then you reinstall it. After the first install, on the phone: Settings → General → VPN & Device Management → trust the developer.

## Releasing

GitHub Actions builds releases ([.github/workflows/release.yml](../.github/workflows/release.yml)) when a `v*` tag is pushed:

```bash
git tag v1.0.0
git push origin v1.0.0
```

The workflow runs on `macos-26-intel` (the Apple Silicon runners can be out of capacity; the build is universal either way) and:

1. builds `BB Tracker.app` (`VERSION` from the tag, ad-hoc signature: there is no certificate on the runner);
2. packs it into a disk image `BB-Tracker-<version>.dmg` (`scripts/make-dmg.sh`) and publishes a GitHub release with that file and generated notes;
3. updates the version and `sha256` in the Homebrew cask ([Casks/bb-tracker.rb](../Casks/bb-tracker.rb)) and commits it to `main`.

Run `git pull` after a release to get the cask commit.

The disk image window (background with an arrow, icon positions) comes from two prepared files in `Resources/dmg`: `background.tiff` and `DS_Store`. `make-dmg.sh` only copies them, so it needs no Finder and works on the runner. To change the design, edit `scripts/make-dmg-background.swift` and run `./scripts/make-dmg-layout.sh` locally: it lays the window out in Finder (macOS asks once for permission to control Finder) and saves both files. Keep the volume name "BB Tracker": the layout refers to the background through it.

### Homebrew

The cask lives in this repository, so the repository itself is a tap:

```bash
brew tap lightsuner/bb-tracker https://github.com/lightsuner/bb-tracker
brew install --cask lightsuner/bb-tracker/bb-tracker
```

Since Homebrew 6, casks from non-official taps must be trusted: installing by the full name (`lightsuner/bb-tracker/bb-tracker`) trusts just this cask, after that the short name works for upgrades.

The app cannot go into the official `homebrew/cask` (plain `brew install --cask bb-tracker` without a tap) yet. It requires two things (Homebrew's Acceptable Casks and Package Acceptance Policy):

- **Gatekeeper.** The app must pass Gatekeeper: signed with a Developer ID and notarized by Apple (casks that fail are disabled since September 1, 2026). That needs the Apple Developer Program ($99 a year) and signing plus notarization in the release workflow.
- **Notability.** A self-submission by the repository owner needs at least 90 forks, 90 watchers or 225 stars (30 / 30 / 75 when someone else submits it), and the repository must be at least 30 days old.

Then: `brew audit --cask --new --online` and a pull request to `Homebrew/homebrew-cask`.

Without that, the shortest install is a separate tap repository named `homebrew-tap`: `brew install --cask lightsuner/tap/bb-tracker` taps it automatically in one command.

## Known issues

- **The menu bar icon may be hidden.** When the menu bar is crowded (an active app with a long menu, such as Xcode), macOS hides some icons. Switch to Finder or free up space.
- **Keychain prompts.** All passwords are stored in one Keychain item and read once per launch. Local builds are signed with the self-signed "BBTracker Local Signing" certificate, releases are signed ad-hoc. After every new build macOS asks once for access to the passwords: without a Team ID the Keychain ties the item to the hash of that build (`cdhash:` partition). Without rebuilds there are no prompts after **Always Allow**. Only a signature with a Team ID (Apple Development or Developer ID) removes the prompts across builds.
- **Gatekeeper.** Releases are not notarized, so after installing or updating macOS blocks the first launch: System Settings → Privacy & Security → **Open Anyway**.
