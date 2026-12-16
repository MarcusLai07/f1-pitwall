import Foundation

/// Finding an update: reading GitHub's latest release, and whether it's newer than this copy
@MainActor
func updaterChecks(_ c: Checks) {
    c.check("updater: versions compare as numbers, part by part") {
        c.expect(Updater.isNewer("0.10.0", than: "0.9.2"), "0.10.0 is newer than 0.9.2")
        c.expect(!Updater.isNewer("0.9.2", than: "0.10.0"), "0.9.2 isn't newer than 0.10.0")
        c.expect(Updater.isNewer("1.0.0", than: "0.99.99"), "1.0.0 is newer than 0.99.99")
        c.expect(!Updater.isNewer("0.2.0", than: "0.2.0"), "a version isn't newer than itself")
        c.expect(!Updater.isNewer("1.2", than: "1.2.0"), "1.2 and 1.2.0 are the same")
        c.expect(Updater.isNewer("1.2.1", than: "1.2"), "1.2.1 is newer than 1.2")
    }

    c.check("updater: a release gives its version, notes, page, zip and checksum") {
        let r = try Updater.parse(release())
        c.expect(r?.version, "0.2.0", "version")
        c.expect(r?.notes, "## What's new", "notes")
        c.expect(r?.page.absoluteString, "https://example.com/releases/v0.2.0", "page")
        c.expect(r?.asset.absoluteString, "https://example.com/PitWall-0.2.0.zip", "asset")
        c.expect(r?.digest, "sha256:00ff", "digest")
    }

    c.check("updater: a release marked as a prerelease or draft is never offered") {
        // Marking a bad release as a prerelease is how it's withdrawn (AGENTS.md, Ship)
        c.expect(try Updater.parse(release(prerelease: true)), nil, "prerelease")
        c.expect(try Updater.parse(release(draft: true)), nil, "draft")
    }

    c.check("updater: a release without Pit Wall's zip is never offered") {
        c.expect(try Updater.parse(release(zip: "Other-0.2.0.zip")), nil, "another zip")
        c.expect(try Updater.parse(release(zip: "PitWall-0.2.0.dmg")), nil, "not a zip")
    }

    c.check("updater: an answer that isn't a release is an error, not \"up to date\"") {
        c.expectThrows("an error page") { _ = try Updater.parse(Data("<html>".utf8)) }
        c.expectThrows("another JSON answer") { _ = try Updater.parse(Data(#"{"message": "rate limited"}"#.utf8)) }
    }
}

/// GitHub's answer for a release, in its shape, with another file listed before the zip
private func release(zip: String = "PitWall-0.2.0.zip", draft: Bool = false, prerelease: Bool = false) -> Data {
    Data("""
    {"tag_name": "v0.2.0", "body": "## What's new", "html_url": "https://example.com/releases/v0.2.0",
     "draft": \(draft), "prerelease": \(prerelease),
     "assets": [
       {"name": "checksums.txt", "browser_download_url": "https://example.com/checksums.txt", "digest": null},
       {"name": "\(zip)", "browser_download_url": "https://example.com/\(zip)", "digest": "sha256:00ff"}
     ]}
    """.utf8)
}
