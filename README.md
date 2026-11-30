# WiFi Pulse

Native macOS app (SwiftUI, Swift 6, macOS 26) showing live Wi-Fi health and speed in plain English.


![Overview: grade, signal, live speed and latency](Design/Screenshots/01-overview.webp)

| Speed test | Channel map | Light mode |
|---|---|---|
| ![Speed test running](Design/Screenshots/03-speed-test-running.webp) | ![Nearby networks channel map](Design/Screenshots/07-channel-map.webp) | ![Overview in light mode](Design/Screenshots/10-overview-light.webp) |

<sub>Screenshots use the built-in demo mode: every network name and number is fictional.</sub>

## Run

```bash
open WiFiPulse.xcodeproj          # then ⌘R
xcodebuild -scheme WiFiPulse build
xcodebuild -scheme WiFiPulse test # grading, insights, counters, parsers, channel math, events
```

No third-party packages. Runs in the App Sandbox with Hardened Runtime (see Security).

## Layout

| Folder | What's there |
|---|---|
| `WiFiPulse/App` | App entry, `AppState` (single source of truth and the sampling lifecycle), window visibility |
| `WiFiPulse/Services` | CoreWLAN, byte counters (`sysctl NET_RT_IFLIST2`), ping, gateway, VPN path, scan, speed test |
| `WiFiPulse/Logic` | Pure, unit-tested rules: grading thresholds, insights, units, channel math, parsers, glossary |
| `WiFiPulse/DesignSystem` | Motion tokens (`quick` / `standard` / `gentle`), palette, type, responsive width classes |
| `WiFiPulse/Views` | One full-width page with toolbar tabs (⌘1–⌘5): Overview, Speed Test, Nearby (channel map), History, Events; plus Settings |
| `Design/Icon` | Icon renderer (`swift render-icon.swift <dir>`), 1024 px master, Icon Composer layers |

## Lifecycle and energy

- All sampling starts from one `.task(id: isVisible)` in `RootView`. Minimise, cover or hide the window and
  it's cancelled: no pings, no CoreWLAN monitoring, ~0% CPU. Closing the window quits the app and terminates
  any child process.
- On-screen changes are published once per second in a single burst so the window idles between ticks.
  CoreWLAN reads run off the main thread. The heartbeat ripple runs in Core Animation, and the chart slide
  is a pure transform.

## Responsive layout

Width classes for the detail column: **compact** < 640 pt (one column), **regular** < 1000 pt (full-width
hero, paired cards), **wide** (main and side columns). The header picks the richest of three layouts that fits.
The minimum window size (760 × 560) is enforced on the `NSWindow`.

## Debug hooks (Debug builds only, compiled out of Release)

- `-demoMode YES`: fictional live data (network, traffic, pings, scan, speed test, leaderboard) for demos; real sensors and saved tests are untouched.
- `-portfolioShots YES` (with `-demoMode YES`): captures every page at 1440 × 900 with the window shadow into the container's `tmp/portfolio`.
- `-lifecycleSelfTest YES`: minimises, then restores the window, to check pause/resume.
- `-actionsSelfTest YES`: runs a scan and a speed test, to check both work inside the sandbox.
- `-sampleSavedTests YES`: loads demo speed tests from a throwaway temp file (never touches real history).
- `-layoutSnapshots on [-snapshotSection speedTest|nearby|…]`: steps through four window sizes and saves PNGs of the window (top and scrolled to bottom) to the container's `tmp/layout-snapshots`.

## Security

| Area | What the app does |
|---|---|
| Sandbox | App Sandbox + Hardened Runtime. Entitlements: `app-sandbox`, `network.client` (outgoing only), `personal-information.location`, `files.user-selected.read-write` (CSV export to a place you pick). No file access outside its container, no incoming connections, no debugger attach in Release. |
| Network out | ICMP echo to the router and the ping target every 2 s while the window is visible (in-process socket, no `ping` binary). Apple's `networkQuality` only when you start a speed test. No HTTP code, analytics or update checks. |
| Files | Export writes only where you choose in a Save panel (`files.user-selected.read-write`). CSV fields that start with = + - @ are prefixed with ' so a hostile Wi-Fi name can't run as a spreadsheet formula. |
| External programs | Exactly one: `/usr/bin/networkQuality`, on an allowlist in `ProcessRunner`, started without a shell, 8 MB output cap, 120 s timeout. |
| Untrusted input | ICMP replies are bounds-checked and matched on identifier and sequence number. Speed-test JSON is decoded into numbers with plausibility limits. Nothing received is executed or evaluated. The only things kept are measurements and network names, in the saved-tests file. |
| Disk | Inside the app's sandbox container (`~/Library/Containers/<bundle id>`) only: a tiny preferences plist and `speed-tests.json` (saved speed tests, capped at 10,000 ≈ 3 MB, written atomically). Live history and events stay in memory with hard caps (4 h / 500 events) and vanish on quit. Release builds log only lifecycle and result lines to the system log, which macOS rotates itself. |
| Location | Only `authorizationStatus` and `requestWhenInUseAuthorization` are called, because macOS requires the permission to reveal Wi-Fi names. The app never asks for or reads coordinates. |
| Signing | Ad-hoc ("Sign to Run Locally"): fine on this Mac. Sharing it needs a Developer ID signature and notarisation. |

## Known limits

- MCS index and spatial streams aren't in public CoreWLAN, so they're hidden (no private APIs).
- Network name and BSSID need Location permission; the dashboard explains this and offers the prompt.
- Some routers ignore pings; the latency card says so and leaves that hop out of the grade.

## Credits and licence

Made by [Jax](https://justxploring.com/about). More about the app at [justxploring.com/wifipulse](https://justxploring.com/wifipulse).

Released under the [MIT Licence](LICENSE).
