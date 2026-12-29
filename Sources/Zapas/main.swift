import AppKit
import ZapasCore

// Without arguments this is the menu bar app. With them, a way to look inside or set it up from Terminal.
let arguments = Array(CommandLine.arguments.dropFirst())

func standardInput() -> Data { FileHandle.standardInput.readDataToEndOfFile() }

switch arguments.first {
case "--probe":
    // Asks the named services (or the four subscriptions) right now and prints what they said.
    // `--probe --times [--apart]`: only how long it takes to ask them the way an open panel does, or the clock.
    let named = arguments.dropFirst().compactMap(ServiceID.init)
    // A web page cannot be read without an application and its run loop.
    _ = NSApplication.shared
    var isDone = false
    if arguments.contains("--times") {
        let started = Date()
        Task { @MainActor in
            Source.hurry(!arguments.contains("--apart"))
            await withTaskGroup(of: String.self) { group in
                for service in named.isEmpty ? [.claude, .codex, .antigravity, .grok] : named {
                    group.addTask { "\(service.name) \((try? await Source.read(service)) == nil ? "–" : "+") \(String(format: "%.1f", Date().timeIntervalSince(started)))" }
                }
                for await line in group { print(line) }
            }
            isDone = true
        }
    } else { Task { @MainActor in
        for service in named.isEmpty ? ServiceID.menuBar : named {
            let started = Date()
            do {
                let reading = try await Source.read(service)
                let text = (try? Storage.encoder.encode(reading)).map { String(decoding: $0, as: UTF8.self) } ?? ""
                print(t("\(service.name) \(String(format: "%.1f", Date().timeIntervalSince(started))) с\n\(text)", "\(service.name) \(String(format: "%.1f", Date().timeIntervalSince(started))) s\n\(text)"))
            } catch { print("\(service.name): \((error as? SourceError)?.message ?? "\(error)")") }
        }
        isDone = true
    } }
    while !isDone { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.2)) }

case "--usage":
    // Counts the tokens from the logs again, apart from what the app has counted, and prints what they come to.
    // `--usage --times <a copy of usage.db>`: what it costs to ask it and to add what is new.
    let period = arguments.dropFirst().first.flatMap(UsagePeriod.init) ?? .month
    var isCounted = false
    if arguments.dropFirst().first == "--times", let copy = arguments.dropFirst(2).first {
        Task { @MainActor in
            let history = UsageHistory(file: URL(filePath: copy))
            func time(_ name: String, _ work: () async throws -> String) async {
                let started = clock(), result = (try? await work()) ?? "–"
                print(name, clock() - started, "µs of processor", result)
            }
            // The second time nothing has changed.
            for _ in 1...2 {
                for period in UsagePeriod.allCases {
                    await time("report \(period.rawValue)") {
                        let total = try await history.report(period, of: ServiceID.withUsage, prices: .bundled).total
                        return "\(total.answers) answers, \(total.tokens.total) tokens"
                    }
                }
            }
            for _ in 1...3 { await time("read") { try await history.read(ServiceID.withUsage); return "" } }
            isCounted = true
        }
        while !isCounted { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
        exit(0)
    }
    Task { @MainActor in
        let history = UsageHistory(file: FileManager.default.temporaryDirectory.appending(path: "zapas-usage-\(UUID().uuidString).db"))
        let started = Date()
        do {
            try await history.read(ServiceID.withUsage)
            let passed = Date().timeIntervalSince(started), report = try await history.report(period, of: ServiceID.withUsage, prices: .bundled)
            print("\(period.title), \(String(format: "%.1f", passed)) s")
            func line(_ name: String, _ one: Spending) {
                let tokens = one.tokens
                print("\(name): \(Format.money(one.dollars, "USD")), \(one.answers) answers, input \(tokens.input), write \(tokens.write) + \(tokens.writeLong), read \(tokens.read), output \(tokens.output)\(one.unpriced > 0 ? ", without a price \(one.unpriced)" : "")")
            }
            for service in ServiceID.withUsage {
                line(service.name, report.services[service] ?? Spending())
                for model in report.models[service] ?? [] { line("  " + model.name, model.spending) }
            }
            line("=", report.total)
            for column in report.columns { print(column.start.formatted(.iso8601), ServiceID.withUsage.map { "\($0.rawValue) \(Format.money(column.services[$0]?.dollars ?? 0, "USD")) \((column.services[$0]?.tokens.total ?? 0) / 1000)k" }.joined(separator: ", ")) }
            print("cache saved \(Format.money(report.total.saved, "USD"))")
        } catch { print(error) }
        await history.forget()
        isCounted = true
    }
    while !isCounted { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.2)) }

case "--set-key":
    // The key comes through stdin, so it stays out of the shell history and the process list.
    guard let service = arguments.dropFirst().first.flatMap(ServiceID.init), service.connection == .key else {
        print(t("Zapas --set-key openRouter|elevenLabs < файл", "Zapas --set-key openRouter|elevenLabs < file")); exit(2)
    }
    let key = String(decoding: standardInput(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !key.isEmpty, Keychain.save(key, for: service.rawValue) else { print(t("Ключ не збережено", "The key was not saved")); exit(1) }
    print(t("Ключ \(service.name) збережено в Keychain", "The \(service.name) key is saved in the Keychain"))

case "--set-manual":
    guard let balances = try? Storage.decoder.decode([ManualBalance].self, from: standardInput()) else { print(t("Очікую JSON-масив", "A JSON array is expected")); exit(2) }
    var snapshot = Storage.load()
    snapshot.manual = balances
    Storage.save(snapshot)
    print(t("Збережено: \(balances.count)", "Saved: \(balances.count)"))

default:
    ZapasApp.main()
}
