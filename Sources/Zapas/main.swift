import AppKit
import ZapasCore

// Without arguments this is the menu bar app. With them, a way to look inside or set it up from Terminal.
let arguments = Array(CommandLine.arguments.dropFirst())

func standardInput() -> Data { FileHandle.standardInput.readDataToEndOfFile() }

switch arguments.first {
case "--probe":
    // Asks the named services (or the four subscriptions) right now and prints what they said.
    let named = arguments.dropFirst().compactMap(ServiceID.init)
    // A web page cannot be read without an application and its run loop.
    _ = NSApplication.shared
    var isDone = false
    Task { @MainActor in
        for service in named.isEmpty ? ServiceID.menuBar : named {
            let started = Date()
            do {
                let reading = try await Source.read(service)
                let text = (try? Storage.encoder.encode(reading)).map { String(decoding: $0, as: UTF8.self) } ?? ""
                print(t("\(service.name) \(String(format: "%.1f", Date().timeIntervalSince(started))) с\n\(text)", "\(service.name) \(String(format: "%.1f", Date().timeIntervalSince(started))) s\n\(text)"))
            } catch { print("\(service.name): \((error as? SourceError)?.message ?? "\(error)")") }
        }
        isDone = true
    }
    while !isDone { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.2)) }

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
