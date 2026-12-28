import Foundation
import SQLite3

/// Just enough of SQLite. One connection is used from one place at a time.
final class SQLite {
    struct Failure: Error { var message: String }

    private let base: OpaquePointer

    /// `isForeign`: somebody else's file. It is never written to, and nothing appears next to it.
    init(_ file: URL, isForeign: Bool = false) throws {
        var base: OpaquePointer?
        var name = file.path, flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        if isForeign {
            // With nothing in its journal the file is complete by itself. Opened as usual, it would want the journal back.
            let journal = (try? FileManager.default.attributesOfItem(atPath: file.path + "-wal"))?[.size] as? Int ?? 0
            name = file.absoluteString + (journal > 0 ? "?mode=ro" : "?immutable=1")
            flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI
        }
        guard sqlite3_open_v2(name, &base, flags | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let base else {
            defer { sqlite3_close_v2(base) }
            throw Failure(message: base.map { String(cString: sqlite3_errmsg($0)) } ?? "–")
        }
        self.base = base
        sqlite3_busy_timeout(base, 2000)
    }

    deinit { sqlite3_close_v2(base) }

    private var failure: Failure { Failure(message: String(cString: sqlite3_errmsg(base))) }

    func run(_ script: String) throws {
        guard sqlite3_exec(base, script, nil, nil, nil) == SQLITE_OK else { throw failure }
    }

    /// All or nothing.
    func together(_ work: () throws -> Void) throws {
        try run("BEGIN IMMEDIATE")
        do {
            try work()
            try run("COMMIT")
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }

    /// A question that is asked many times.
    func prepare(_ question: String) throws -> Statement {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(base, question, -1, &statement, nil) == SQLITE_OK, let statement else { throw failure }
        return Statement(statement) { [base] in Failure(message: String(cString: sqlite3_errmsg(base))) }
    }

    final class Statement {
        private let statement: OpaquePointer
        private let failure: () -> Failure

        fileprivate init(_ statement: OpaquePointer, failure: @escaping () -> Failure) {
            self.statement = statement
            self.failure = failure
        }

        deinit { sqlite3_finalize(statement) }

        /// Nil is NULL. Only numbers and texts are ever written.
        func run(_ values: [Any?] = [], row: (Statement) -> Void = { _ in }) throws {
            defer {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
            }
            for (index, value) in values.enumerated() {
                let place = Int32(index + 1)
                switch value {
                case let value as Int: sqlite3_bind_int64(statement, place, Int64(value))
                case let value as Int64: sqlite3_bind_int64(statement, place, value)
                case let value as Double: sqlite3_bind_double(statement, place, value)
                case let value as String: sqlite3_bind_text(statement, place, value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                default: sqlite3_bind_null(statement, place)
                }
            }
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_ROW: row(self)
                case SQLITE_DONE: return
                default: throw failure()
                }
            }
        }

        func int(_ column: Int32) -> Int { Int(sqlite3_column_int64(statement, column)) }
        func double(_ column: Int32) -> Double? { sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : sqlite3_column_double(statement, column) }
        func text(_ column: Int32) -> String? { sqlite3_column_text(statement, column).map { String(cString: $0) } }
        func data(_ column: Int32) -> Data {
            sqlite3_column_blob(statement, column).map { Data(bytes: $0, count: Int(sqlite3_column_bytes(statement, column))) } ?? Data()
        }
    }
}
