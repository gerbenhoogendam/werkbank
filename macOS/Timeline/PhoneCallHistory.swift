import Foundation
import Observation
import SQLite3

/// Gesprekken van de iPhone (Telefoon en FaceTime) uit de belgeschiedenis die macOS zelf via iCloud op de Mac zet
/// (~/Library/Application Support/CallHistoryDB), als op de iPhone "Bellen via andere apparaten" aan staat. Alleen
/// gelezen, van een kopie: de database is in gebruik. De sandbox laat die map lezen via een uitzondering in
/// Werkbank.entitlements. WhatsApp-gesprekken staan er niet in (18 dec nagekeken: alleen Telefoon en FaceTime).
@MainActor @Observable final class PhoneCallHistory {
    static let shared = PhoneCallHistory()

    struct Call: Sendable {
        var start: Date
        var end: Date
        /// Naam zoals de iPhone hem kende (uit zijn contacten), anders nil.
        var name: String?
        var number: String
        /// "iPhone" of "FaceTime".
        var service: String
    }

    /// Telt op als er nieuwe gesprekken gelezen zijn: de tijdlijn rekent dan opnieuw.
    private(set) var revision = 0
    @ObservationIgnored private var all: [Call] = []
    @ObservationIgnored private var readAt: Date?
    @ObservationIgnored private var reading = false

    /// De gesprekken van een dag, uit wat al gelezen is. Is dat ouder dan een minuut, dan wordt buiten de hoofddraad
    /// opnieuw gelezen (daarna `revision`).
    func calls(from start: Date, to end: Date) -> [Call] {
        refreshIfNeeded()
        return all.filter { $0.end > start && $0.start < end }
    }

    /// Alles wat er is, voor zoeken.
    func everything() -> [Call] {
        refreshIfNeeded()
        return all
    }

    private func refreshIfNeeded() {
        guard !TestMode.isOn, !Klantversie.aan, !reading, readAt.map({ Date.now.timeIntervalSince($0) > 60 }) ?? true else { return }
        reading = true
        Task {
            let calls = await Task.detached(priority: .utility) { Self.read() }.value
            reading = false
            readAt = .now
            guard let calls else { return }
            let changed = calls.count != all.count || calls.last?.start != all.last?.start
            all = calls
            if changed { revision += 1 }
        }
    }

    // MARK: Lezen

    /// De echte thuismap (niet die van de sandbox).
    private nonisolated static var folder: URL? {
        guard let home = getpwuid(getuid())?.pointee.pw_dir else { return nil }
        return URL(fileURLWithPath: String(cString: home)).appendingPathComponent("Library/Application Support/CallHistoryDB")
    }

    /// Alle gesprekken die opgenomen of gevoerd zijn; nil als de map niet te lezen is.
    private nonisolated static func read() -> [Call]? {
        guard let folder else { return nil }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("Belgeschiedenis", isDirectory: true)
        try? FileManager.default.removeItem(at: copy)
        guard (try? FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)) != nil else { return nil }
        defer { try? FileManager.default.removeItem(at: copy) }
        let name = "CallHistory.storedata"
        // Met het logboek (-wal) erbij: daar staan de gesprekken van de laatste uren nog in.
        for suffix in ["", "-wal", "-shm"] {
            let source = folder.appendingPathComponent(name + suffix)
            do {
                try FileManager.default.copyItem(at: source, to: copy.appendingPathComponent(name + suffix))
            } catch where suffix.isEmpty {
                return nil
            } catch {}
        }
        var db: OpaquePointer?
        guard sqlite3_open_v2(copy.appendingPathComponent(name).path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            sqlite3_close(db)
            return nil
        }
        defer { sqlite3_close(db) }
        let sql = """
            SELECT ZDATE, ZDURATION, ZSERVICE_PROVIDER, ZNAME,
                   COALESCE((SELECT ZHANDLE.ZNORMALIZEDVALUE FROM ZHANDLE
                             WHERE ZCALLRECORD.ZADDRESS = ZHANDLE.ZVALUE AND ZHANDLE.ZNORMALIZEDVALUE IS NOT NULL
                             ORDER BY ZHANDLE.Z_PK DESC LIMIT 1), ZCALLRECORD.ZADDRESS)
            FROM ZCALLRECORD
            WHERE ZDURATION > 0 OR ZANSWERED = 1
            ORDER BY ZDATE
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        func text(_ column: Int32) -> String? {
            sqlite3_column_text(statement, column).map { String(cString: $0) }.flatMap { $0.isEmpty ? nil : $0 }
        }
        var calls: [Call] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            // Core Data telt in seconden vanaf 1 januari 2001 (nagekeken met het laatste gesprek van vandaag).
            let start = Date(timeIntervalSinceReferenceDate: sqlite3_column_double(statement, 0))
            // Een opgenomen gesprek zonder duur (komt voor bij inkomende): als één minuut.
            let duration = max(sqlite3_column_double(statement, 1), 60)
            let service = text(2) == "com.apple.FaceTime" ? "FaceTime" : "iPhone"
            calls.append(Call(start: start, end: start.addingTimeInterval(duration), name: text(3),
                              number: text(4) ?? "", service: service))
        }
        return calls
    }
}
