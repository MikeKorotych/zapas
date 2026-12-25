import Testing
@testable import ZapasCore

/// Runs a test or a suite in one language, whatever the Mac speaks.
struct Speaking: SuiteTrait, TestTrait, TestScoping {
    let language: Language
    var isRecursive: Bool { true }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        try await Language.$forced.withValue(language) { try await function() }
    }
}

extension Trait where Self == Speaking {
    static var inUkrainian: Speaking { Speaking(language: .ukrainian) }
    static var inEnglish: Speaking { Speaking(language: .english) }
}
