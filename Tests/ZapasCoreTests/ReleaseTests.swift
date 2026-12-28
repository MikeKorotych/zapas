import Foundation
import Testing
@testable import ZapasCore

struct ReleaseTests {
    private let notes = "- Updates by itself.\n- Faster.\n\nOpen the disk image.\n\n---\n\n- Оновлюється сам.\n- Швидше.\n\nВідкрийте образ.\n"

    @Test func newsAreInTheLanguageOfTheApp() {
        #expect(Release(version: "1.5", notes: notes, language: .english).news == ["Updates by itself.", "Faster."])
        #expect(Release(version: "1.5", notes: notes, language: .ukrainian).news == ["Оновлюється сам.", "Швидше."])
    }

    @Test func notesMayBeMissingOrInOneLanguage() {
        #expect(Release(version: "1.5", notes: nil, language: .english).news.isEmpty)
        #expect(Release(version: "1.5", notes: "- Only this.", language: .ukrainian).news == ["Only this."])
    }

    @Test func onlyTheFirstLookOfADayIsCounted() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Kyiv")!
        let evening = Date(timeIntervalSince1970: 1_798_408_800), later = evening.addingTimeInterval(60), tomorrow = evening.addingTimeInterval(86_400)
        #expect(ReleaseFeed.url(lastCounted: nil, now: evening, calendar: calendar) == ReleaseFeed.ofRelease)
        #expect(ReleaseFeed.url(lastCounted: evening, now: later, calendar: calendar) == ReleaseFeed.ofRepository)
        #expect(ReleaseFeed.url(lastCounted: evening, now: tomorrow, calendar: calendar) == ReleaseFeed.ofRelease)
    }
}

/// The script that starts the app again after an update, with a made-up app and `opener` that only writes down what it was asked for.
struct RelaunchTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "zapas-relaunch-\(UUID().uuidString)")
    private var app: String { folder.appending(path: "My (1) App.app").path }
    private var opened: String? { try? String(contentsOf: folder.appending(path: "opened"), encoding: .utf8) }

    /// Build 6 is on the disk; the update was started from the build in `from`.
    private func watch(from build: String, waitingFor pid: Int32) throws -> Process {
        try FileManager.default.createDirectory(atPath: app + "/Contents/MacOS", withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleVersion": "6"], format: .xml, options: 0).write(to: URL(fileURLWithPath: app + "/Contents/Info.plist"))
        let opener = folder.appending(path: "opener").path
        try "#!/bin/sh\necho \"$@\" > \"$(dirname \"$0\")/opened\"\n".write(toFile: opener, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: opener)
        return try Relaunch.watch(app: app, build: build, pid: pid, grace: 0, opener: opener)
    }

    private func sleeper(_ seconds: String, at path: String = "/bin/sleep") throws -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = [seconds]
        try process.run()
        return process
    }

    @Test func startsAnAppThatStayedClosed() async throws {
        let old = try sleeper("1")
        let shell = try watch(from: "5", waitingFor: old.processIdentifier)
        #expect(opened == nil)
        old.waitUntilExit()
        shell.waitUntilExit()
        #expect(opened == "-g \(app)\n")
    }

    @Test func leavesARunningAppAlone() async throws {
        let old = try sleeper("0")
        old.waitUntilExit()
        try FileManager.default.createDirectory(atPath: app + "/Contents/MacOS", withIntermediateDirectories: true)
        // A link and not a copy: macOS does not let copies of its own tools run.
        try FileManager.default.createSymbolicLink(atPath: app + "/Contents/MacOS/App", withDestinationPath: "/bin/sleep")
        // Long enough for the slowest Mac: it is stopped at the end of the test.
        let new = try sleeper("600", at: app + "/Contents/MacOS/App")
        defer { new.terminate() }
        let shell = try watch(from: "5", waitingFor: old.processIdentifier)
        shell.waitUntilExit()
        #expect(opened == nil)
    }
}
