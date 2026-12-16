<div align="center">

<img src="PitWall/Resources/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width="112" alt="">

# Pit Wall

**Formula 1 live timing, a 3D track map and car telemetry, in one native Mac window.**<br>
Follow a session as it happens, or replay any session of the season. No account needed.

<a href="https://github.com/MarcusLai07/f1-pitwall/releases/latest"><img src="https://img.shields.io/badge/Download_for_Mac-e10600?style=for-the-badge&logo=apple&logoColor=white" alt="Download for Mac" height="36"></a>

[![Latest release](https://img.shields.io/github/v/release/MarcusLai07/f1-pitwall?style=flat-square&label=release&color=e10600)](https://github.com/MarcusLai07/f1-pitwall/releases/latest)
[![macOS 15 or later](https://img.shields.io/badge/macOS-15%2B-4c4c4c?style=flat-square&logo=apple&logoColor=white)](#install)
[![Apple silicon and Intel](https://img.shields.io/badge/Apple_silicon_%2B_Intel-4c4c4c?style=flat-square)](#install)
[![MIT license](https://img.shields.io/badge/license-MIT-4c4c4c?style=flat-square)](LICENSE)
[![Sponsor](https://img.shields.io/badge/%E2%9D%A4_Sponsor-db61a2?style=flat-square&logo=github&logoColor=white)](https://github.com/sponsors/MarcusLai07)

[Features](#features) · [Install](#install) · [With or without F1 TV](#with-or-without-f1-tv) · [Performance](#light-on-your-mac) · [Build from source](#build-from-source)

<br>

<img src="docs/media/window.png" width="900" alt="Pit Wall replaying the 2026 Abu Dhabi Grand Prix: the timing tower with every sector time, the 3D track map with every car, telemetry for Hamilton and Leclerc with the gap between them, race control, the sector leaderboard and team radio">

</div>

<br>

Pit Wall gives you a race engineer's view of a Formula 1 session. Timing, car positions, telemetry, race control and team radio share one board and one clock, so when a gap starts to close you can find the two cars on the track, compare what their drivers are doing, and check whether the stewards are looking at it.

It covers the rest of the weekend too. A race brief sets out the forecast, the tyres, the rules and the penalties before the start, and the championship and season calendar are a click away in the header.

Everything is native: SwiftUI for the board, Metal for the track map. Replaying a race with every panel open takes [about 10% of one CPU core](#light-on-your-mac) on an Apple M5.

## Features

### The board

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/media/map.png" alt="The 3D track map at Yas Marina: the track edged in sector colours, numbered team-coloured cars, two picked drivers named, and green rings on cars within a second of the car ahead">
<br><b>3D track map.</b> The circuit to scale, with its real climbs and drops, edged in sector colours and marked with its corners and overtake zones. Every car is a numbered dot in its team's colour. Move, rotate and zoom freely, or follow one driver. In races, a green ring marks a car within a second of the one ahead while overtaking is enabled. Banners drop in for a new fastest lap or a new leader.
</td>
<td width="50%" valign="top">
<img src="docs/media/telemetry.png" alt="Telemetry cards for Hamilton in P7 and Leclerc in P8: speed, gear, throttle, brake, RPM lights and a trace of the last few seconds, and between them the gap of 13.840 seconds, with Leclerc 0.669 faster on the last lap and closing">
<br><b>Telemetry for up to three cars.</b> Click drivers in the tower to compare their speed, gear, RPM, throttle and brake, with a trace of the last few seconds. The cards stay in race order, and between each two you see the gap now and the difference between their last laps. With nobody picked, the panel follows the leader. Live telemetry needs an <a href="#with-or-without-f1-tv">F1 TV sign-in</a>; replays don't.
</td>
</tr>
</table>

- **Timing tower.** Positions, intervals and gaps, last and best laps, all three sectors with their mini-sectors, tyre and tyre age, pit stops and places gained. In qualifying it marks the drivers in the drop zone and dims the ones knocked out.
- **Sector leaderboard.** Every driver's best time in each sector, ranked, with the session's best in purple.
- **Team radio.** Every clip as it's released, ready to play. Switch on transcripts to read them as well, made by speech recognition on your Mac.
- **Session header.** Time remaining, lap count, track status, the circuit's time beside yours, and the weather at the track.

### Strategy and stewards

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/media/racebrief.png" alt="The race brief: race-day weather, what's at stake, this weekend's tyres, rules and penalties, and the circuit guide">
<br><b>Race brief.</b> The race-day forecast, what's at stake in both championships, Pirelli's compounds and any stint limit, how many stops the race usually takes, the tyre sets each driver has left, and a guide to the circuit. The weekend's rules, grid drops and stewards' decisions come from the FIA's own documents, with links to them. In a replay, the documents, standings and tyre sets are as they stood at that moment.
</td>
<td width="50%" valign="top">
<img src="docs/media/tyres.png" alt="Hamilton's tyre history: a soft set for laps 1 to 16, a pit stop, then a medium set">
<br><b>Tyre history.</b> Click a driver's tyre for every set they've run: new or used, the laps on it and its best lap. Between the sets is each pit stop, with its time in the pit lane and, where there's car data to work it out from, an estimate of how long the car stood still.
</td>
</tr>
</table>

These share a drawer under the timing tower:

- **Race control.** Every message, newest first, with blue flags hidden until you ask for them. New ones pop up above the drawer.
- **Investigations.** Each incident in one place: the cars, the reason, its latest status and any penalty.
- **Track limits.** Every driver's deleted laps, black and white flags and penalties, and the corners where they went wide.
- **Lap times.** Every lap of every driver in one table, with personal and overall bests, pit laps and the tyre each lap was set on.
- **Race trace.** Each car's gap to the leader, lap by lap. In practice and qualifying it charts lap times instead.

A replay has every lap and pit stop from the start. Live, they're recorded from when Pit Wall starts watching.

### The season

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/media/championship.png" alt="The drivers' championship after round 23, with the title decided">
<br><b>Championship.</b> Drivers' and constructors' standings, with who can still win and how many points are left. Open a driver to see their season race by race, or the Teams tab for each team's drivers, engine and base.
</td>
<td width="50%" valign="top">
<img src="docs/media/calendar.png" alt="The season calendar: March 2027 with its race weekends marked, beside the Bahrain Grand Prix's sessions in your time and a countdown to the first">
<br><b>Season calendar.</b> A month grid with the race weekends marked, beside each round's sessions in your time zone. With nothing live, the header counts down to the next session.
</td>
</tr>
</table>

### Live and replay

- **Replay like a video.** Play, pause, skip 10 seconds, drag to any moment, or run at up to 16×. The whole board moves with you, and **Go live** takes you back.
- **In step with your stream.** If the timing runs ahead of the broadcast you're watching, click the source in the header and hold it back by up to five minutes.
- **No account needed.** Replays have the whole board. Live, F1's free feed covers timing, sectors and race control, and Pit Wall works out where each car is from its mini-sector times. Signing in to F1 TV adds exact positions, telemetry and team radio: see [With or without F1 TV](#with-or-without-f1-tv).
- **Your layout.** Drag the gaps between panels to resize them, and hide the ones you don't need from the **View** menu.

<details>
<summary><b>Controls and shortcuts</b></summary>

<br>

| To | Do this |
|---|---|
| Pick a session, or sign in to F1 TV | ⌘O, or click the session name |
| Follow live | ⇧⌘L |
| Play or pause a replay | Space |
| Skip 10 seconds | ← → |
| Show or hide the drawer, telemetry, sector leaderboard or team radio | ⌥⌘1 to ⌥⌘4 |
| Pick a driver | Click them in the tower; click again to drop them |
| See a driver's tyre history | Click their tyre |
| Move, rotate or zoom the map | Drag, right-drag (or Shift-drag), scroll or pinch |
| Fit the whole track | Double-click the map |
| Label every car, or follow the driver you picked last | **Names** and **Follow** on the map |

</details>

## Install

1. Download **PitWall-x.y.z.zip** from the [latest release](https://github.com/MarcusLai07/f1-pitwall/releases/latest), unzip it and drag **Pit Wall** into Applications.
2. Open it. Pit Wall isn't notarized by Apple, so the first time macOS stops it: open **System Settings → Privacy & Security** and click **Open Anyway**.
3. Click the session name in the header (or press ⌘O) to follow a live session or pick one to replay.

Pit Wall keeps itself up to date. When a new release is out, an **Update** button appears in its header (or use **Pit Wall → Check for Updates…**). It downloads the release from GitHub, checks it's intact and signed by the same developer, swaps it in and reopens.

## With or without F1 TV

You don't need an account. Sign in with your F1 TV account (in the session picker, ⌘O) for more:

| | Without an account | Signed in to F1 TV |
|---|---|---|
| **Live** | F1's free feed: timing, sectors and race control. Cars on the map are placed from their mini-sector times, usually within about 50 m. | Exact car positions, telemetry and team radio as well |
| **Replays** | Any session of the season, rebuilt from [OpenF1](https://openf1.org)'s free data | From F1's own archive, a little finer |

Your password goes only to F1. Pit Wall keeps just the sign-in token, in your Keychain.

<details>
<summary><b>How replays work without an account</b></summary>

<br>

Replaying a session rebuilds it from OpenF1: laps with sector and mini-sector results, positions, gaps, tyres, pit stops, race control, weather, team radio, car positions and telemetry. The timing loads in 5 to 30 seconds. Car positions and telemetry then load in 2.5-minute windows from wherever you are in the replay, up to 20 minutes ahead, because OpenF1 allows 30 requests a minute and sends its biggest tables slowly. The source chip says **loading cars** while the window you're watching is still on its way, and the map places cars from the timing meanwhile.

It's a little coarser than F1's archive: gaps update every few seconds, mini-sectors fill in evenly through each sector, and pit stops are timed from their lane time. A session more than six hours over doesn't change, so its data is kept in the app's Caches folder (up to 600 MB), and opening it again takes about a second.

</details>

## Light on your Mac

Pit Wall started as a browser extension. Replaying a session there cost about **510 MB** of memory and kept about **90% of a CPU core** busy, mostly from the 3D map redrawing on every display frame. This app does the same work natively:

| | Memory | CPU |
|---|---|---|
| Open, nothing loaded | 45 MB | 0% |
| Live board: timing, map and race control | 81 MB | under 1% |
| Replaying a race at 1×, the whole board | about 200 MB | about 10% of one core |

Measured on a Release build on an Apple M5, with CPU as the time used over 60 to 90 seconds.

<details>
<summary><b>How</b></summary>

<br>

- **SwiftUI** for the board. Each panel has a host of its own and redraws only when what it shows changes: the store works out each panel's view of the timing once per update.
- **Core Animation** for motion: rows sliding to new places, times rolling, flashes and pulses. The system's render server runs it, so it costs the app no CPU per frame.
- **AppKit drawing** for telemetry, which changes 8 times a second, so a tick never makes the window lay itself out again.
- **Metal** for the track map. It redraws at most 30 times a second, and only while something moves. A paused replay draws nothing.
- **Packed numeric buffers** for car positions and telemetry, parsed off the main thread. The downloaded text isn't kept.

</details>

## Build from source

```bash
brew install xcodegen
```

```bash
xcodegen generate && open PitWall.xcodeproj
```

Then run the **PitWall** scheme. The project is generated from [`project.yml`](project.yml), so add files on disk and run `xcodegen generate` again rather than editing the Xcode project. To build your own copy, change `DEVELOPMENT_TEAM` in `project.yml` to your team, or sign it to run locally.

<details>
<summary><b>Releases, the brief's data, and how it's laid out</b></summary>

<br>

**Releases.** To publish one, which copies of Pit Wall then offer as an update, run this from a clean `main` (it needs the [GitHub CLI](https://cli.github.com)):

```bash
Scripts/release.sh 0.2.0
```

It sets the version, builds for Apple silicon and Intel, zips the app, tags `v0.2.0`, pushes and creates the GitHub release. The notes list the commits since the last release, or pass a Markdown file as the second argument.

**The race brief's data.** A workflow ([`weekend-data.yml`](.github/workflows/weekend-data.yml)) reads the FIA's event documents with [`Scripts/update-weekend.mjs`](Scripts/update-weekend.mjs) and publishes `weekend.json` on the `weekend-data` branch. [`Timer`](Timer), a scheduled task on [Trigger.dev](https://trigger.dev), starts it every 15 minutes, because GitHub's own schedule skips most of its runs. Pirelli's compound nominations are kept by hand in [`data/nominations.json`](data/nominations.json), with [`Scripts/update-nominations.mjs`](Scripts/update-nominations.mjs).

**Checks.** `Scripts/test.sh` runs the logic checks, and `Scripts/shot.sh board board.png` draws the window, or any one panel, to an image. Neither opens the app. Pull requests run the checks.

**Screenshots.** Launched with `-PitWallReplay '<session as JSON>'`, Pit Wall loads that replay and plays it; add `-PitWallReplayAt 40` to start 40 minutes in and `-PitWallSelect 16,44` to pick drivers.

| Folder | What's in it |
|---|---|
| `PitWall/Core` | The store, F1's JSON topics and how their patches merge, the car sample buffers, cars placed from the timing |
| `PitWall/Data` | F1 TV sign-in, the season catalog, the live feed (SignalR over server-sent events), archive replay and OpenF1 replay |
| `PitWall/Map` | The Metal track map: circuits, the coordinate fit, cars, labels and camera |
| `PitWall/UI` | The window: header, timing tower, telemetry, race control, replay bar and session picker |
| `PitWall/Features/History` | Laps, pit stops and stewards' cases through a session, the drawer, and the tyre popover |
| `PitWall/Features/Brief` | The race brief |
| `PitWall/Features/Season` | Championship, calendar and the next-session countdown |
| `PitWall/Features/Radio` | Team radio playback and transcripts |
| `PitWall/Features/Board` | Map banners and the sector leaderboard |
| `PitWall/Features/Update` | Updating from GitHub releases |
| `PitWall/Resources/Circuits` | Track outlines and 3D geometry for 24 circuits |
| `Tests`, `Renders` | Logic checks, and panels drawn to a PNG: command-line tools, not part of the app |
| `Scripts`, `data` | Releases, tests and renders, the race brief's data, the app icon |
| `Timer` | The Trigger.dev task that starts the race brief's data job |

</details>

## Not affiliated

Pit Wall is an unofficial project and isn't associated with Formula 1 or its companies. F1, FORMULA ONE and related marks are trademarks of Formula One Licensing B.V. Timing comes from F1's live feed and archive and from [OpenF1](https://openf1.org); standings from [Jolpica](https://github.com/jolpica/jolpica-f1); forecasts from [Open-Meteo](https://open-meteo.com).

## License

[MIT](LICENSE)
