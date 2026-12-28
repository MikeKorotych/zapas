import Foundation

/// What is known about a version newer than this one.
public struct Release: Equatable, Sendable {
    public var version: String
    /// Both languages, English first, with a line of dashes between them.
    private var notes: String

    public init(version: String, notes: String?) { (self.version, self.notes) = (version, notes ?? "") }

    /// What has changed, in the language of the app, a line for each thing.
    public var news: [String] { news(in: .current) }

    /// Only the points of the list are news.
    func news(in language: Language) -> [String] {
        let parts = notes.components(separatedBy: "\n---\n")
        let mine = language == .ukrainian ? parts.last! : parts[0]
        return mine.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix("- ") }.map { String($0.dropFirst(2)) }
    }
}

/// Where the app looks for new versions. Both addresses hold the same signed file.
///
/// GitHub counts how often a file of a release is taken. The first look of a day goes there, so that the number of running
/// copies can be guessed without the app telling anything about itself. The other looks take the file from the repository.
public enum ReleaseFeed {
    public static let ofRelease = URL(string: "https://github.com/MikeKorotych/zapas/releases/latest/download/appcast.xml")!
    public static let ofRepository = URL(string: "https://raw.githubusercontent.com/MikeKorotych/zapas/main/appcast.xml")!
    /// How often to look.
    public static let pace: TimeInterval = 60 * 60

    public static func url(lastCounted: Date?, now: Date, calendar: Calendar = .current) -> URL {
        lastCounted.map { calendar.isDate($0, inSameDayAs: now) } == true ? ofRepository : ofRelease
    }
}

/// Makes sure the app is running after an update.
///
/// Sparkle starts the new version only if its helper noticed that the old one was running. Under a heavy load it can miss that
/// (seen once in 17 updates), and then the app is replaced and stays closed. This small script outlives the app and looks after it.
public enum Relaunch {
    /// Arguments: the process to wait for, the app, its build before the update, seconds left for Sparkle, what opens an app.
    static let script = """
    pid=$0; app=$1; build=$2; grace=$3; opener=$4
    runs() { /bin/ps -axo comm= | /usr/bin/grep -Fq "$app/Contents/MacOS/"; }
    for _ in $(/usr/bin/seq 240); do /bin/kill -0 "$pid" 2>/dev/null || break; /bin/sleep 0.5; done
    /bin/kill -0 "$pid" 2>/dev/null && exit 0
    for _ in $(/usr/bin/seq 120); do
      now=$(/usr/bin/plutil -extract CFBundleVersion raw "$app/Contents/Info.plist" 2>/dev/null) && [ "$now" != "$build" ] && break
      /bin/sleep 0.5
    done
    /bin/sleep "$grace"
    runs || "$opener" -g "$app"
    """

    /// Call it right before the app quits for an update.
    @discardableResult
    public static func watch(app: String, build: String, pid: Int32 = getpid(), grace: Int = 5, opener: String = "/usr/bin/open") throws -> Process {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", script, String(pid), app, build, String(grace), opener]
        shell.standardInput = FileHandle.nullDevice
        shell.standardOutput = FileHandle.nullDevice
        shell.standardError = FileHandle.nullDevice
        try shell.run()
        return shell
    }
}
