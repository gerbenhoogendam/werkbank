import Foundation
import WerkbankCore

/// Mail op schijf (in Caches, iOS mag het opruimen): de inbox, gesprekken en de mails zelf. Zo staat bij het openen
/// meteen wat er de vorige keer was; `PhoneGmail` werkt het daarna bij. Een mail zelf (raw) verandert nooit, een
/// gesprek wel (nieuwe antwoorden, labels): dat wordt bij het openen altijd opnieuw opgehaald.
/// In de testmodus een eigen map, zodat verzonnen mail en echte mail nooit door elkaar lopen.
enum PhoneMailCache {
    private static let folder: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent(TestMode.isOn ? "PhoneMail-test" : "PhoneMail", isDirectory: true)
        // De verzonnen mails krijgen bij elke start dezelfde id's: zonder dit staat er de inhoud van een vorige keer.
        if TestMode.isOn { try? FileManager.default.removeItem(at: url) }
        for sub in ["threads", "raw"] {
            try? FileManager.default.createDirectory(at: url.appendingPathComponent(sub), withIntermediateDirectories: true)
        }
        return url
    }()

    private static let queue = DispatchQueue(label: "PhoneMailCache", qos: .utility)

    // MARK: Inbox

    static func loadInbox() -> [String: [GmailMailItem]] {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("inbox.json")) else { return [:] }
        return (try? JSONDecoder().decode([String: [GmailMailItem]].self, from: data)) ?? [:]
    }

    static func saveInbox(_ inbox: [String: [GmailMailItem]]) {
        write(try? JSONEncoder().encode(inbox), to: folder.appendingPathComponent("inbox.json"))
    }

    // MARK: Gesprekken

    static func thread(_ threadID: String) -> [GmailThreadMessage]? {
        guard let data = try? Data(contentsOf: threadURL(threadID)) else { return nil }
        return try? JSONDecoder().decode([GmailThreadMessage].self, from: data)
    }

    static func saveThread(_ messages: [GmailThreadMessage], id threadID: String) {
        write(try? JSONEncoder().encode(messages), to: threadURL(threadID))
    }

    // MARK: Mails (raw)

    static func raw(_ messageID: String) -> Data? {
        try? Data(contentsOf: rawURL(messageID))
    }

    static func hasRaw(_ messageID: String) -> Bool {
        FileManager.default.fileExists(atPath: rawURL(messageID).path)
    }

    static func saveRaw(_ data: Data, id messageID: String) {
        write(data, to: rawURL(messageID))
    }

    /// Gesprekken en mails die een maand niet zijn bijgewerkt gaan weg.
    static func prune() {
        queue.async {
            let limit = Date().addingTimeInterval(-30 * 86_400)
            for sub in ["threads", "raw"] {
                let dir = folder.appendingPathComponent(sub)
                let files = (try? FileManager.default.contentsOfDirectory(
                    at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
                for file in files {
                    let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                    if let date, date < limit { try? FileManager.default.removeItem(at: file) }
                }
            }
        }
    }

    // MARK: Hulp

    /// Ook het omzetten naar JSON gebeurt in de wachtrij: de hele inbox, bij elke mail die weggaat, is te veel voor de
    /// hoofddraad.
    private static func write(_ data: @autoclosure @escaping () -> Data?, to url: URL) {
        queue.async { try? data()?.write(to: url, options: .atomic) }
    }

    /// Gmail-id's zijn hexadecimaal; voor de zekerheid alleen letters en cijfers in een bestandsnaam.
    private static func safe(_ id: String) -> String {
        String(id.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    private static func threadURL(_ id: String) -> URL {
        folder.appendingPathComponent("threads/\(safe(id)).json")
    }

    private static func rawURL(_ id: String) -> URL {
        folder.appendingPathComponent("raw/\(safe(id)).eml")
    }
}
