import Foundation
import WerkbankCore

/// Gmail in de testmodus (`-memoryStore`, zie `TestMode`): vier verzonnen mailboxen met verzonnen mails, alleen in het
/// geheugen. `PhoneGmail.api` stuurt in de testmodus elk verzoek hierheen in plaats van naar Google, dus niets gaat
/// over het netwerk: lezen, archiveren, gelezen maken, verplaatsen, versturen en mappen werken op deze kopie.
@MainActor
final class TestGmail {
    static let shared = TestGmail()

    static let accounts = ["gh@voorbeeld.nl", "support@voorbeeld.nl", "notify@voorbeeld.nl", "info@voorbeeld.nl"]
    /// De gesprekken met een ster in de app (`PhoneStars`): Robin en Kade.
    static let starredThreads: Set<String> = ["ttest0003", "ttest0004"]

    private struct Message {
        let id: String
        let threadID: String
        let account: String
        var labels: [String]
        let from: String
        let to: String
        let subject: String
        let body: String
        let date: Date
        var attachment = false
        var messageID: String { "<\(id)@test.voorbeeld.nl>" }
    }

    private var messages: [Message] = []
    private var counter = 0
    /// Concepten: concept-id → bericht-id.
    private var drafts: [String: String] = [:]

    private init() {
        let plan: [(account: Int, from: String, subject: String, body: String, hoursAgo: Double, unread: Bool, extra: [String], attachment: Bool)] = [
            (0, "Helpdesk Noord <it@helpdesknoord.voorbeeld.nl>", "Wachtwoord verlopen",
             "Hoi,\n\nEen medewerker kan sinds vanochtend niet meer inloggen op de laptop. Kun je kijken?\n\nGroet,\nHelpdesk Noord", 0.2, true, [], false),
            (0, "Bakkerij Zon <info@bakkerijzon.voorbeeld.nl>", "Kassa start niet op",
             "Goedemorgen,\n\nVanochtend start de kassa niet meer op, het scherm blijft zwart. Wil je langskomen?\n\nBakkerij Zon", 3, true, [], true),
            (0, "Jan Vos <jan@janvos.voorbeeld.nl>", "Nieuwe laptop instellen",
             "Hoi,\n\nDe nieuwe laptop is binnen. Wanneer kun je hem komen instellen?\n\nJan", 6, false, [], false),
            (0, "Robin de Wit <robin@dewit.voorbeeld.nl>", "Re: Offerte werkplekken januari",
             "Hoi,\n\nDank voor de offerte. We willen graag beginnen met de eerste vijf werkplekken.\n\nRobin", 30, false, ["STARRED"], false),
            (0, "Kade Bos <kade@bos.voorbeeld.nl>", "Contract verlengen 2027",
             "Goedemiddag,\n\nHet huidige contract loopt op 31 december af. Zullen we een afspraak maken?\n\nKade", 120, false, ["STARRED"], false),
            (1, "Studio Licht <hallo@studiolicht.voorbeeld.nl>", "Mailbox vol",
             "Ik krijg de melding dat mijn mailbox vol is, wat moet ik weggooien?", 2, true, [], false),
            (1, "Lotte Smit <lotte@smit.voorbeeld.nl>", "Re: Printer tweede verdieping",
             "Hij doet het weer, dank je wel!", 26, false, [], false),
            (2, "Backupserver <backup@nas.voorbeeld.nl>", "Backup mislukt: NAS-02",
             "De taak Dagelijks is mislukt. Doel: OPSLAG-02 / Backup.", 1, true, [], false),
            (2, "Monitor <monitor@voorbeeld.nl>", "Schijf bijna vol: SRV-01",
             "Schijf C: van SRV-01 is voor 92% vol.", 8, true, [], false),
            (3, "Nieuwsbrief <nieuws@leverancier.voorbeeld.nl>", "Nieuw in december",
             "De nieuwe prijslijst staat online.", 48, false, [], false),
        ]
        for (index, item) in plan.enumerated() {
            let id = String(format: "test%04d", index)
            var labels = ["INBOX"] + item.extra
            if item.unread { labels.append("UNREAD") }
            messages.append(Message(id: id, threadID: "t" + id, account: Self.accounts[item.account], labels: labels,
                                    from: item.from, to: Self.accounts[item.account], subject: item.subject,
                                    body: item.body, date: Date().addingTimeInterval(-item.hoursAgo * 3600),
                                    attachment: item.attachment))
        }
        counter = plan.count
    }

    // MARK: Verzoeken

    func respond(_ path: String, query: [URLQueryItem], method: String, body: Data?, account: String) -> Data {
        let parts = path.split(separator: "/").map(String.init)
        let value = { (name: String) in query.first { $0.name == name }?.value }
        switch (method, parts.first ?? "", parts.count) {
        case ("GET", "messages", 1):
            return list(account: account, labels: query.filter { $0.name == "labelIds" }.compactMap(\.value),
                        text: value("q") ?? "", max: Int(value("maxResults") ?? "") ?? 50, after: value("pageToken"))
        case ("GET", "messages", 2):
            guard let message = messages.first(where: { $0.id == parts[1] }) else { return json([:]) }
            return value("format") == "raw" ? json(["raw": Base64URL.encode(raw(message))]) : json(metadata(message))
        case ("GET", "threads", 2):
            let thread = messages.filter { $0.threadID == parts[1] && $0.account == account }.sorted { $0.date < $1.date }
            return json(["messages": thread.map(metadata)])
        case ("POST", "threads", 3) where parts[2] == "modify":
            change(account: account, body: body) { $0.threadID == parts[1] }
        case ("POST", "threads", 3) where parts[2] == "trash":
            relabel(account: account, add: ["TRASH"], remove: ["INBOX"]) { $0.threadID == parts[1] }
        case ("POST", "messages", 3) where parts[2] == "modify":
            change(account: account, body: body) { $0.id == parts[1] }
        case ("POST", "messages", 3) where parts[2] == "trash":
            relabel(account: account, add: ["TRASH"], remove: ["INBOX"]) { $0.id == parts[1] }
        case ("POST", "messages", 2) where parts[1] == "send":
            let message = add(account: account, body: body, labels: ["SENT"])
            return json(["id": message.id, "threadId": message.threadID])
        case ("POST", "messages", 2) where parts[1] == "import":
            let labels = ((try? JSONSerialization.jsonObject(with: body ?? Data())) as? [String: Any])?["labelIds"] as? [String]
            let message = add(account: account, body: body, labels: labels ?? ["INBOX"])
            return json(["id": message.id, "threadId": message.threadID])
        case ("GET", "labels", 1):
            return json(["labels": labels.map { ["id": $0.id, "name": $0.name, "type": $0.system ? "system" : "user"] }])
        case ("GET", "labels", 2):
            let mine = messages.filter { $0.account == account && $0.labels.contains(parts[1]) }
            return json(["id": parts[1], "messagesTotal": mine.count,
                         "threadsUnread": Set(mine.filter { $0.labels.contains("UNREAD") }.map(\.threadID)).count])
        case ("GET", "drafts", 1):
            return json(["drafts": drafts.map { ["id": $0.key, "message": ["id": $0.value]] }])
        case ("POST", "drafts", 1), ("PUT", "drafts", 2):
            let object = (try? JSONSerialization.jsonObject(with: body ?? Data())) as? [String: Any]
            let message = (try? JSONSerialization.data(withJSONObject: object?["message"] ?? [:])) ?? Data()
            let id = parts.count == 2 ? parts[1] : "d" + UUID().uuidString.prefix(8)
            if let old = drafts[id] { messages.removeAll { $0.id == old } }
            drafts[id] = add(account: account, body: message, labels: ["DRAFT"]).id
            return json(["id": id])
        case ("DELETE", "drafts", 2):
            if let old = drafts.removeValue(forKey: parts[1]) { messages.removeAll { $0.id == old } }
        default:
            break
        }
        return json([:])
    }

    private let labels: [(id: String, name: String, system: Bool)] = [
        ("INBOX", "INBOX", true), ("SENT", "SENT", true), ("DRAFT", "DRAFT", true), ("TRASH", "TRASH", true),
        ("SPAM", "SPAM", true), ("STARRED", "STARRED", true), ("UNREAD", "UNREAD", true),
        ("Label_klanten", "Klanten", false), ("Label_facturen", "Klanten/Facturen", false),
    ]

    private func list(account: String, labels: [String], text: String, max: Int, after token: String?) -> Data {
        // Zoeken op Message-ID (verplaatsen controleert of een mail er al staat): op de kop van de mail.
        if text.hasPrefix("rfc822msgid:") {
            let wanted = "<" + text.dropFirst("rfc822msgid:".count) + ">"
            let found = messages.filter { $0.account == account && $0.messageID == wanted && !$0.labels.contains("TRASH") }
            return json(["messages": found.map { ["id": $0.id, "threadId": $0.threadID] }])
        }
        let words = text.lowercased().split(separator: " ").map(String.init).filter { !$0.contains(":") }
        var seen = Set<String>()
        let found = messages
            .filter { message in
                message.account == account && labels.allSatisfy(message.labels.contains)
                    && (labels.contains("TRASH") || !message.labels.contains("TRASH"))
                    && words.allSatisfy { word in
                        [message.subject, message.from, message.body].contains { $0.lowercased().contains(word) }
                    }
            }
            .sorted { $0.date > $1.date }
            .filter { seen.insert($0.threadID).inserted }
        // Bladzijden zoals bij Gmail: de sleutel is hier waar de volgende begint.
        let start = Int(token ?? "") ?? 0
        var page: [String: Any] = ["messages": found.dropFirst(start).prefix(max).map { ["id": $0.id, "threadId": $0.threadID] }]
        if start + max < found.count { page["nextPageToken"] = String(start + max) }
        return json(page)
    }

    private func metadata(_ message: Message) -> [String: Any] {
        let headers = [["name": "From", "value": message.from], ["name": "To", "value": message.to],
                       ["name": "Subject", "value": message.subject]]
        return ["id": message.id, "threadId": message.threadID, "labelIds": message.labels,
                "snippet": String(message.body.replacingOccurrences(of: "\n", with: " ").prefix(140)),
                "internalDate": String(Int64(message.date.timeIntervalSince1970 * 1000)),
                "payload": ["mimeType": message.attachment ? "multipart/mixed" : "text/plain",
                            "headers": headers] as [String: Any]]
    }

    private func raw(_ message: Message) -> Data {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, d MMM yyyy HH:mm:ss Z"
        var content = "Content-Type: text/plain; charset=utf-8\n\n\(message.body)"
        if message.attachment {
            content = """
            Content-Type: multipart/mixed; boundary="deel"

            --deel
            \(content)
            --deel
            Content-Type: text/plain; name="Foutmelding.txt"
            Content-Disposition: attachment; filename="Foutmelding.txt"

            E-204: geen beeld
            --deel--
            """
        }
        let text = """
        From: \(message.from)
        To: \(message.to)
        Subject: \(message.subject)
        Date: \(formatter.string(from: message.date))
        Message-ID: \(message.messageID)
        MIME-Version: 1.0
        \(content)
        """
        return Data(text.replacingOccurrences(of: "\n", with: "\r\n").utf8)
    }

    private func change(account: String, body: Data?, where match: (Message) -> Bool) {
        let object = (try? JSONSerialization.jsonObject(with: body ?? Data())) as? [String: Any]
        relabel(account: account, add: object?["addLabelIds"] as? [String] ?? [],
                remove: object?["removeLabelIds"] as? [String] ?? [], where: match)
    }

    private func relabel(account: String, add: [String], remove: [String], where match: (Message) -> Bool) {
        for index in messages.indices where messages[index].account == account && match(messages[index]) {
            var labels = messages[index].labels.filter { !remove.contains($0) }
            for label in add where !labels.contains(label) { labels.append(label) }
            messages[index].labels = labels
        }
    }

    /// Een verstuurde of geïmporteerde mail: onderwerp en ontvanger uit de kop, de rest als tekst.
    private func add(account: String, body: Data?, labels: [String]) -> Message {
        let object = (try? JSONSerialization.jsonObject(with: body ?? Data())) as? [String: Any]
        let raw = (object?["raw"] as? String).flatMap(Base64URL.decode) ?? Data()
        let text = String(decoding: raw, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        let head = text.components(separatedBy: "\n\n").first ?? ""
        func header(_ name: String) -> String {
            head.components(separatedBy: "\n").first { $0.lowercased().hasPrefix(name + ":") }
                .map { String($0.dropFirst(name.count + 1)).trimmingCharacters(in: .whitespaces) } ?? ""
        }
        counter += 1
        let id = String(format: "test%04d", counter)
        let message = Message(id: id, threadID: (object?["threadId"] as? String) ?? "t" + id, account: account,
                              labels: labels, from: labels.contains("SENT") ? account : header("from"),
                              to: header("to"), subject: header("subject"),
                              body: text.components(separatedBy: "\n\n").dropFirst().joined(separator: "\n\n"),
                              date: Date())
        messages.append(message)
        return message
    }

    private func json(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
    }
}
