## Workflow

This repo follows the owner's workflow from Graphitree: the stations work moves through from an idea to production, what each is for, when work leaves it, and which skill to use there. Before you start a task, run `graphitree workflow` or call Graphitree's MCP tool `get_workflow`, and follow what it says. The repo's own skills come first. Graphitree's skills for the stations they leave empty are linked into `.agents/skills/` and `.claude/skills/` and kept out of git, so don't commit them or copy them in.

## Workflow in this repo

Pit Wall is a public, MIT-licensed Mac app in SwiftUI and Metal. Its owner is the only person
running it today. The README says what it does and how the folders are laid out. The Xcode project
is generated from `project.yml`.

**Commands**

- Check the app. Go by the exit code, because Xcode can print simulator warnings that don't matter:

  ```bash
  xcodegen generate -q
  xcodebuild -project PitWall.xcodeproj -scheme PitWall -configuration Debug -destination "platform=macOS" -derivedDataPath build.noindex/debug CODE_SIGNING_ALLOWED=NO build -quiet
  ```

- After changing the data job, run its check, `node --test Scripts/update-weekend.test.mjs`, then run it
  without publishing. It reads the last two events' documents again and takes up to two minutes:
  `node Scripts/update-weekend.mjs --out build.noindex/weekend.json`.
  Compare the result with `git show origin/weekend-data:weekend.json`.
- Tests and renders: none yet. The agreed next task adds `Scripts/test.sh` (logic) and
  `Scripts/shot.sh` (panels and the map, drawn offscreen) as command-line tools that never launch
  the app. That change updates this section.

**Stations**

- **Orient:** run `git fetch`, then `git status -sb`. If the checkout is behind GitHub, say so and
  ask before pulling.
- **Shape and Plan:** designs, mock-ups, plans and release notes go in the main checkout's `notes/`,
  never a worktree's. It's git-ignored, so a worktree's copy is deleted with it.
- **Build:** logic is test-first once `Scripts/test.sh` exists. In a team, only the lead commits
  `PitWall.xcodeproj`: a worker generates it to build, restores it before reporting, and the lead
  generates it again after joining the lanes.
- **Prove:** the checks above. Until `Scripts/shot.sh` exists, report a change on screen as not
  checked, unless you rendered it offscreen another way.
- **Integrate:** every change goes this way, quick fixes too. Work on a branch, never on `main`, and
  commit there without asking, each commit ending with the `Co-Authored-By` trailer. When the owner
  says the work is ready, push the branch and open a pull request. The owner merges it, as a squash,
  so each one is a line in the release notes. Say in the pull request if it touches `data/`.
- **Ship:** only when the owner asks for a release. The app has its own updater, so the Sparkle
  steps in `mac-release` don't apply.
  1. Start from a clean `main`, level with GitHub, with the checks passing.
  2. Write `notes/release-X.Y.Z.md` for readers. Stop at "What's new": the script adds Install.
  3. Show the owner the version, the commits going in and the notes, and wait for a yes to that
     version.
  4. Run `Scripts/release.sh X.Y.Z notes/release-X.Y.Z.md`. It has no dry run, and it pushes `main`
     and publishes in one go. This is the only push to `main` the owner allows.
  5. Check that GitHub's latest release is the new version and that its zip downloads and matches
     its checksum. The owner installs it with the app's Update button.
  - If an update is bad, offer to run `gh release edit vX.Y.Z --prerelease`, which stops the app
    offering it. The fix goes out as a higher version.
- **After it ships:** a mistake that came back gets a line under Gotchas.
- Apart from `Timer/` (see Gotchas), there is no server, database or web page, so `deploy`,
  `backup-restore`, `postgres-standards`, `auth-standards`, `db-exposure`, `abuse-protection`,
  `react-standards` and `prove-ui` don't apply.

**Never**

- Launch a built copy without asking, each time. It shares the installed app's bundle ID, so also
  its layout, caches and F1 TV sign-in. Only measuring CPU and memory, or trying an update with
  `PITWALL_UPDATE_FEED`, needs a launch. Quit only the copy you started.
- Sign in or out of F1 TV, or read its token from the Keychain.
- Change what installed copies use to find and trust an update: the signing team, the bundle ID, the
  repo's name, the `vX.Y.Z` tags or the `PitWall-X.Y.Z.zip` name.
- Change the shape of `data/nominations.json` or `weekend.json` without the owner's yes. Installed
  copies read the first straight from `main` and the second from the `weekend-data` branch, so a
  merge to `data/` is live at once.

**Gotchas**

- **New files:** after adding, moving or removing one, run `xcodegen generate` and commit the project
  with it. Never edit the Xcode project by hand.
- **Motion:** anything that moves constantly goes through Core Animation or an AppKit view, because a
  SwiftUI animation lays out its whole host on every frame. Views read the store's snapshots, never
  `store.state`. The README has the CPU budget.
- **A build registers itself** with macOS as another Pit Wall. When you're done with one, run
  `/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u <path to PitWall.app>`.
- **README images:** a change to the header, tower or telemetry makes `docs/media` and its alt text
  out of date.
- **OpenF1** allows 30 requests a minute, so don't load replays over and over.
- **The data job** is started by the task in `Timer/`, which runs on the owner's Trigger.dev account, not
  by GitHub's schedule. A change there does nothing until the owner deploys it: in `Timer/`, `npm ci`, then
  `npx trigger.dev@latest deploy --env prod`. It uses a GitHub token limited to this repo and to
  "Actions: read and write", kept in Trigger.dev as `PITWALL_GITHUB_TOKEN`, and stops when that expires.
  Before a race weekend, check that `gh run list --workflow weekend-data.yml` shows a run every 15 minutes,
  all passing.
- **The signing certificate** expires on 10 June 2027. Its replacement must be from the same team.
