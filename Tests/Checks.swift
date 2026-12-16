import Foundation

/// The check that's running, for when it crashes: a crash ends the run, and says nothing by itself
nonisolated(unsafe) private var running = strdup("")

/// Runs the checks one after another and says which failed, and where
@MainActor
final class Checks {
    private let only: String?
    private var ran = 0
    private var failed = 0
    /// What's gone wrong in the check that's running
    private var problems: [String] = []

    /// `only`: run just the checks with this in their name
    init(only: String?) {
        self.only = only
        // Nothing waits in a buffer that a crash would lose
        setbuf(stdout, nil)
        for crash in [SIGTRAP, SIGILL, SIGSEGV, SIGABRT] {
            signal(crash) { _ in
                // Only plain writes are safe in here
                let said: StaticString = "✗ crashed in: "
                write(STDOUT_FILENO, said.utf8Start, said.utf8CodeUnitCount)
                if let running { write(STDOUT_FILENO, running, strlen(running)) }
                write(STDOUT_FILENO, "\n", 1)
                _exit(1)
            }
        }
    }

    /// One check, named for the behaviour it holds the app to
    func check(_ name: String, _ body: () throws -> Void) {
        if let only, !name.localizedCaseInsensitiveContains(only) { return }
        ran += 1
        free(running)
        running = strdup(name)
        problems = []
        do {
            try body()
        } catch {
            problems.append("threw \(error)")
        }
        guard !problems.isEmpty else { return }
        failed += 1
        print("✗ \(name)")
        for p in problems { print("    \(p)") }
    }

    func expect<T: Equatable>(_ got: T, _ want: T, _ what: String = "", file: String = #fileID, line: Int = #line) {
        if got != want { note("\(what.isEmpty ? "" : what + ": ")got \(got), want \(want)", file, line) }
    }

    func expect(_ ok: Bool, _ what: String, file: String = #fileID, line: Int = #line) {
        if !ok { note(what, file, line) }
    }

    func expectThrows(_ what: String, file: String = #fileID, line: Int = #line, _ body: () throws -> Void) {
        do {
            try body()
            note("\(what) didn't throw", file, line)
        } catch {}
    }

    private func note(_ problem: String, _ file: String, _ line: Int) {
        problems.append("\(file.split(separator: "/").last ?? ""):\(line): \(problem)")
    }

    /// The tally, and the exit code Scripts/test.sh hands on: none run counts as a failure
    func finish() -> Never {
        if ran == 0 {
            print("No check has \"\(only ?? "")\" in its name")
        } else {
            print(failed == 0 ? "\(ran) checks passed" : "\(failed) of \(ran) checks failed")
        }
        exit(ran > 0 && failed == 0 ? 0 : 1)
    }
}
