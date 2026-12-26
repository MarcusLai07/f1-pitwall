[‹ Pit Wall](../README.md)

# Developing Pit Wall

To build it, see [Build from source](../README.md#build-from-source).

## Releases

To publish one, which copies of Pit Wall then offer as an update, run this from a clean `main` (it needs the [GitHub CLI](https://cli.github.com)):

```bash
Scripts/release.sh 0.2.0
```

It sets the version, builds for Apple silicon and Intel, zips the app, tags `v0.2.0`, pushes and creates the GitHub release. The notes list the commits since the last release, or pass a Markdown file as the second argument.

## The race brief's data

A workflow ([`weekend-data.yml`](../.github/workflows/weekend-data.yml)) reads the FIA's event documents with [`Scripts/update-weekend.mjs`](../Scripts/update-weekend.mjs) and publishes `weekend.json` on the `weekend-data` branch. [`Timer`](../Timer), a scheduled task on [Trigger.dev](https://trigger.dev), starts it every 15 minutes, because GitHub's own schedule skips most of its runs. Pirelli's compound nominations are kept by hand in [`data/nominations.json`](../data/nominations.json), with [`Scripts/update-nominations.mjs`](../Scripts/update-nominations.mjs).

## Checks

`Scripts/test.sh` runs the logic checks, and `Scripts/shot.sh board board.png` draws the window, or any one panel, to an image. Neither opens the app. Pull requests run the checks.

`Scripts/readme-pictures.sh` draws the README's two films and its numbered board again. What the films show is in [`Renders/Film.swift`](../Renders/Film.swift).

## Screenshots

Launched with `-PitWallReplay '<session as JSON>'`, Pit Wall loads that replay and plays it; add `-PitWallReplayAt 40` to start 40 minutes in and `-PitWallSelect 16,44` to pick drivers.

## How it's laid out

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
