<div align="center">

<img src="PitWall/Resources/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width="112" alt="">

# Pit Wall

**F1 live timing, track map and telemetry, as a native Mac app.**<br>
Follow a live session or replay any session of the season, no account needed.<br>
The championship, a race-day brief and the season calendar are one click away.

<a href="https://github.com/MarcusLai07/f1-pitwall/releases/latest"><img src="https://img.shields.io/badge/Download_for_Mac-e10600?style=for-the-badge&logo=apple&logoColor=white" alt="Download for Mac" height="36"></a>

[![Latest release](https://img.shields.io/github/v/release/MarcusLai07/f1-pitwall?style=flat-square&label=release&color=e10600)](https://github.com/MarcusLai07/f1-pitwall/releases/latest)
[![macOS 15 or later](https://img.shields.io/badge/macOS-15%2B-4c4c4c?style=flat-square&logo=apple&logoColor=white)](#install)
[![Apple silicon and Intel](https://img.shields.io/badge/Apple_silicon_%2B_Intel-4c4c4c?style=flat-square)](#install)
[![MIT license](https://img.shields.io/badge/license-MIT-4c4c4c?style=flat-square)](LICENSE)
[![Sponsor](https://img.shields.io/badge/%E2%9D%A4_Sponsor-db61a2?style=flat-square&logo=github&logoColor=white)](https://github.com/sponsors/MarcusLai07)

<br>

<img src="docs/media/window.png" width="900" alt="Pit Wall replaying the 2026 Abu Dhabi Grand Prix: the timing tower, the 3D track map with every car, telemetry for Hamilton and Leclerc, race control, the sector leaderboard and team radio">

</div>

## Install

1. Download **PitWall-x.y.z.zip** from the [latest release](https://github.com/MarcusLai07/f1-pitwall/releases/latest), unzip it and drag **Pit Wall** into Applications.
2. Open it. Pit Wall isn't notarized by Apple, so the first time macOS stops it: open **System Settings → Privacy & Security** and click **Open Anyway**.
3. Click the session name in the header (or press ⌘O) to follow a live session or pick one to replay.

Pit Wall keeps itself up to date. When a new release is out, an **Update** button appears in its header (or use **Pit Wall → Check for Updates…**). It downloads the release from GitHub, checks it's intact and signed by the same developer, swaps it in and reopens.

## What it does

One window with everything on it: the timing tower, a 3D track map, telemetry, the sector leaderboard and team radio, with a drawer for race control and lap data underneath. Drag the gaps between panels to resize them; the **View** menu shows or hides them.

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/media/map.png" alt="The 3D track map at Yas Marina: the track edged in sector colours, numbered team-coloured cars, two picked drivers named, and green rings on cars within a second of the car ahead">
<br><b>3D track map.</b> The circuit at its real width, edged in sector colours, with every car as a numbered, team-coloured dot. Drag, rotate, zoom or follow a driver. Banners drop in for a new fastest lap or leader.
</td>
<td width="50%" valign="top">
<img src="docs/media/telemetry.png" alt="Telemetry cards for Hamilton and Leclerc: speed, gear, throttle, brake, RPM lights and a trace of the last few seconds">
<br><b>Telemetry for up to three cars, side by side.</b> Click drivers in the tower for their speed, gear, RPM, throttle and brake, with a trace of the last few seconds. The cards keep to race order, with the gap between each two cars and their last-lap difference; Reset goes back to the leader.
</td>
</tr>
<tr>
<td valign="top">
<img src="docs/media/racebrief.png" alt="The race brief: race-day weather, what's at stake, this weekend's tyres, rules and penalties, and the circuit guide">
<br><b>Race brief.</b> The race-day forecast, what's at stake, the Pirelli compounds and stint limits, the likely strategy, tyre sets left, and the weekend's rules, grid drops and stewards' decisions, read from the FIA's documents.
</td>
<td valign="top">
<img src="docs/media/tyres.png" alt="Hamilton's tyre history: a soft set for laps 1 to 16, a pit stop, then a medium set">
<br><b>Tyre history.</b> Click a driver's tyre for every set they've run, its laps and best lap, and each pit stop with its time in the pit lane.
</td>
</tr>
<tr>
<td valign="top">
<img src="docs/media/championship.png" alt="The drivers' championship after round 23, with the title decided">
<br><b>Championship.</b> Drivers' and constructors' standings, who can still win and when it's settled, each driver's season race by race, and the teams.
</td>
<td valign="top">
<img src="docs/media/calendar.png" alt="The season calendar: December 2026 with the Abu Dhabi weekend marked, beside its sessions in your time">
<br><b>Season calendar.</b> A month grid in your time zone with race weekends marked, beside each round's sessions. With nothing live, the header counts down to the next one.
</td>
</tr>
</table>

<details>
<summary><b>Everything on the board</b></summary>

<br>

- **Header:** time remaining, laps, track status, track time beside your time, and the weather. The **calendar** and **trophy** buttons open the season calendar and the championship.
- **Timing tower:** positions, gaps, last and best laps, sectors with mini-sectors, tyres, pit stops and places gained. Click a driver to pick them; click their tyre for its history.
- **Drawer** under the tower: race control, investigations (each incident's latest status and penalty), track limits, every lap time, the race trace, and the race brief. New race control messages pop up just above it.
- **Track map:** **names** labels every car, **follow** tracks the driver you picked last, and in races a green ring marks a car within a second of the one ahead while overtaking is enabled.
- **Telemetry** for up to three picked drivers in race order, with the gap and last-lap difference between each two (the leader when none are picked), the **sector leaderboard**, and **team radio** with optional transcripts made on your Mac.
- **Replays:** space plays and pauses, ← → skip 10 seconds, and the bar has 1× to 16×. **Go live** switches back.
- **View** menu (⌥⌘1–4) shows or hides the drawer, telemetry, the sector leaderboard and team radio.

</details>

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

**The race brief's data.** A scheduled workflow ([`weekend-data.yml`](.github/workflows/weekend-data.yml)) reads the FIA's event documents with [`Scripts/update-weekend.mjs`](Scripts/update-weekend.mjs) and publishes `weekend.json` on the `weekend-data` branch: every 15 minutes over a race weekend, every 3 hours otherwise. Pirelli's compound nominations are kept by hand in [`data/nominations.json`](data/nominations.json), with [`Scripts/update-nominations.mjs`](Scripts/update-nominations.mjs).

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
| `PitWall/Resources/Circuits` | Track outlines and 3D geometry for every circuit |
| `Scripts`, `data` | Releases, the race brief's data, the app icon |

</details>

## Not affiliated

Pit Wall is an unofficial project and isn't associated with Formula 1 or its companies. F1, FORMULA ONE and related marks are trademarks of Formula One Licensing B.V. Timing comes from F1's live feed and archive and from [OpenF1](https://openf1.org); standings from [Jolpica](https://github.com/jolpica/jolpica-f1); forecasts from [Open-Meteo](https://open-meteo.com).

## License

[MIT](LICENSE)
