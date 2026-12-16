import Foundation

// Pit Wall's logic checks. Run them with Scripts/test.sh; a word after it picks the checks with
// that word in their name (Scripts/test.sh merge). They use made-up data only: no network, no
// Keychain, and nothing of the installed app's.

// A store makes its cache folders: not in the installed app's
let caches = FileManager.default.temporaryDirectory.appendingPathComponent("PitWallChecks-\(UUID().uuidString)", isDirectory: true)
AppCaches.root = caches

MainActor.assumeIsolated {
    let checks = Checks(only: CommandLine.arguments.dropFirst().first)
    towerChecks(checks)
    replayChecks(checks)
    carPlaceChecks(checks)
    updaterChecks(checks)
    try? FileManager.default.removeItem(at: caches)
    checks.finish()
}
