import Foundation

/// Een stuk van de dag in één venster, één TeamViewer-sessie of één gesprek: van `start` tot `end`, met de delen
/// waarin je muis of toetsenbord gebruikte (`input`).
public struct TimelineSpan: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var app: String
    public var bundleID: String
    public var title: String
    public var input: [ClosedRange<Date>]

    public init(start: Date, end: Date, app: String, bundleID: String = "", title: String,
                input: [ClosedRange<Date>] = []) {
        self.start = start
        self.end = end
        self.app = app
        self.bundleID = bundleID
        self.title = title
        self.input = input
    }

    public var duration: TimeInterval { end.timeIntervalSince(start) }
    public var inputDuration: TimeInterval { input.reduce(0) { $0 + $1.upperBound.timeIntervalSince($1.lowerBound) } }
    var key: String { bundleID + "|" + app + "|" + title }
}

/// Iets dat je kopieerde. `text` is nil als het verborgen is (wachtwoordbeheerder) of niet gelezen mocht worden.
public struct TimelineClip: Codable, Equatable, Sendable {
    public var time: Date
    public var text: String?
    public var concealed: Bool
    public var app: String
    public var title: String

    public init(time: Date, text: String?, concealed: Bool = false, app: String, title: String = "") {
        self.time = time
        self.text = text
        self.concealed = concealed
        self.app = app
        self.title = title
    }
}

/// Wat er op één dag is bijgehouden.
public struct TimelineDay: Codable, Equatable, Sendable {
    public var windows: [TimelineSpan]
    public var teamViewer: [TimelineSpan]
    public var calls: [TimelineSpan]
    public var clips: [TimelineClip]

    public init(windows: [TimelineSpan] = [], teamViewer: [TimelineSpan] = [], calls: [TimelineSpan] = [],
                clips: [TimelineClip] = []) {
        self.windows = windows
        self.teamViewer = teamViewer
        self.calls = calls
        self.clips = clips
    }
}

/// Een venster dat langer open stond, met korte onderbrekingen samengevoegd (de kaarten bovenaan de tijdlijn).
public struct TimelineSession: Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var app: String
    public var bundleID: String
    public var title: String
    public var input: TimeInterval
    public var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// De klant bij een venster, sessie of gesprek, en waaraan hij herkend is.
/// Een treffer bij zoeken in alles wat de tijdlijn vastlegde: per dag één regel per venster (app en titel, ook een
/// tabblad van een browser), sessie of gesprek, met hoe lang en hoe vaak; iets gekopieerds per keer.
public struct TimelineSearchHit: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable { case window, teamViewer, call, clip }
    public var day: Date
    public var start: Date
    public var end: Date
    public var kind: Kind
    public var app: String
    public var bundleID: String
    public var title: String
    public var total: TimeInterval
    public var count: Int
    public var id: String { "\(day.timeIntervalSinceReferenceDate)|\(kind.rawValue)|\(app)|\(title)|\(kind == .clip ? start.timeIntervalSinceReferenceDate : 0)" }

    public init(day: Date, start: Date, end: Date, kind: Kind, app: String, bundleID: String = "", title: String,
                total: TimeInterval, count: Int = 1) {
        self.day = day
        self.start = start
        self.end = end
        self.kind = kind
        self.app = app
        self.bundleID = bundleID
        self.title = title
        self.total = total
        self.count = count
    }
}

public struct TimelineGuess: Equatable, Sendable {
    public var client: String
    public var via: String
}

public enum Timeline {
    /// Een meting verwerken: `title` van `app` stond op `time` voor; `input`: in de meetperiode ervoor muis of
    /// toetsenbord gebruikt. Hetzelfde venster binnen 2½ meetperiode verlengt het laatste stuk; anders begint een nieuw
    /// stuk. `concurrent`: stukken mogen naast elkaar lopen (TeamViewer-sessies), dan wordt elk open stuk met dezelfde
    /// naam verlengd; vensters volgen elkaar op (alleen het laatste stuk).
    public static func record(app: String, bundleID: String = "", title: String, at time: Date, input: Bool,
                              interval: TimeInterval, concurrent: Bool = false, into spans: inout [TimelineSpan]) {
        let key = bundleID + "|" + app + "|" + title
        let reach = interval * 2.5
        let candidates = concurrent ? Array(spans.indices.reversed()) : (spans.indices.last.map { [$0] } ?? [])
        if let index = candidates.first(where: { spans[$0].key == key && time.timeIntervalSince(spans[$0].end) <= reach
                                                  && time >= spans[$0].end }) {
            spans[index].end = time
            if input { addInput(to: &spans[index], at: time, interval: interval) }
            return
        }
        var start = time
        if !concurrent, let last = spans.last, time >= last.end, time.timeIntervalSince(last.end) <= reach {
            start = last.end
        }
        var span = TimelineSpan(start: start, end: time, app: app, bundleID: bundleID, title: title)
        if input { addInput(to: &span, at: time, interval: interval) }
        spans.append(span)
    }

    /// Een meting van een gesprek: het belvenster stond open op `time`. `newCall`: een ander belvenster dan bij de vorige
    /// meting (ContactDesktop opent er één per gesprek); anders verlengt de meting het laatste gesprek. `caller` vult de
    /// titel in, en een naam vervangt een kaal nummer: ContactDesktop toont eerst het nummer en even later de naam uit
    /// zijn telefoonboek.
    public static func recordCall(caller: String?, at time: Date, interval: TimeInterval, newCall: Bool,
                                  into spans: inout [TimelineSpan]) {
        if !newCall, let last = spans.indices.last, time >= spans[last].end,
           time.timeIntervalSince(spans[last].end) <= interval * 2.5 {
            spans[last].end = time
            if let caller, spans[last].title.isEmpty
                || (!spans[last].title.contains(where: \.isLetter) && caller.contains(where: \.isLetter)) {
                spans[last].title = caller
            }
            return
        }
        spans.append(TimelineSpan(start: time, end: time, app: "Bellen", title: caller ?? ""))
    }

    /// De beller uit de teksten van het belvenster van ContactDesktop, in volgorde (rol, tekst): na de kop (de status,
    /// zoals "Verbonden", "Inkomende oproep" of "ITG - 200 Groepsgesprek") de eerste tekst die geen deel van de kop en
    /// geen looptijd is. Zonder kop (een vraag over het venster heen, of nog aan het opbouwen): nil.
    public static func caller(in texts: [(role: String, text: String)]) -> String? {
        guard let heading = texts.firstIndex(where: { $0.role == "AXHeading" }) else { return nil }
        let status = texts[heading].text
        return texts[(heading + 1)...].lazy
            .filter { $0.role == "AXStaticText" }
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty && !status.contains($0)
                && $0.range(of: #"^\d{1,2}:\d{2}(:\d{2})?$"#, options: .regularExpression) == nil }
    }

    private static func addInput(to span: inout TimelineSpan, at time: Date, interval: TimeInterval) {
        let from = max(span.start, time.addingTimeInterval(-interval))
        if let last = span.input.last, last.upperBound >= from.addingTimeInterval(-1) {
            span.input[span.input.count - 1] = last.lowerBound...max(last.upperBound, time)
        } else if from <= time {
            span.input.append(from...time)
        }
    }

    /// Weg van de Mac sinds `date`: wat daarna nog als open meetelde, valt weg.
    public static func cut(_ spans: inout [TimelineSpan], after date: Date) {
        spans.removeAll { $0.start >= date }
        for index in spans.indices where spans[index].end > date {
            spans[index].end = date
            spans[index].input = spans[index].input.compactMap { range in
                range.lowerBound >= date ? nil : range.lowerBound...min(range.upperBound, date)
            }
        }
    }

    /// Geschreven uren die bij `from`–`to` horen: van elke tijdregel het deel naar rato van de overlap, zodat een regel
    /// die over twee sessies loopt niet op beide kaarten helemaal meetelt. Nil als (bijna) niets overlapt.
    public static func writtenShare(_ entries: [(span: ClosedRange<Date>, hours: Double)], from: Date, to: Date) -> Double? {
        let share = entries.reduce(0.0) { total, entry in
            let overlap = min(entry.span.upperBound, to).timeIntervalSince(max(entry.span.lowerBound, from))
            let length = entry.span.upperBound.timeIntervalSince(entry.span.lowerBound)
            return overlap > 0 && length > 0 ? total + entry.hours * overlap / length : total
        }
        return share >= 0.005 ? share : nil
    }

    // MARK: Zoeken

    /// Of `text` alle woorden van de zoekvraag bevat (hoofdletters en accenten tellen niet).
    /// Alle woorden staan erin en geen woord met een min ervoor ("-wifi": zonder wifi); minstens één gewoon woord.
    public static func matches(_ text: String, words: [String]) -> Bool {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        var positive = false
        for word in words {
            if word.count > 1, word.hasPrefix("-") {
                if folded.contains(word.dropFirst()) { return false }
            } else {
                guard folded.contains(word) else { return false }
                positive = true
            }
        }
        return positive
    }

    public static func searchWords(_ query: String) -> [String] {
        query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Alles op de dagen dat bij de zoekvraag past, nieuwste dag eerst en per dag op tijd. Vensters met dezelfde app en
    /// titel worden één regel (eerste keer, totale tijd, aantal keer).
    public static func search(_ query: String, days: [(day: Date, record: TimelineDay)]) -> [TimelineSearchHit] {
        let words = searchWords(query)
        guard !words.isEmpty else { return [] }
        var hits: [TimelineSearchHit] = []
        for (day, record) in days.sorted(by: { $0.day > $1.day }) {
            var found: [TimelineSearchHit] = []
            func grouped(_ spans: [TimelineSpan], kind: TimelineSearchHit.Kind) {
                var index: [String: Int] = [:]
                for span in spans.sorted(by: { $0.start < $1.start }) where matches(span.app + " " + span.title, words: words) {
                    let key = span.app + "\u{1}" + span.title
                    if let at = index[key] {
                        found[at].total += span.duration
                        found[at].count += 1
                    } else {
                        index[key] = found.count
                        found.append(TimelineSearchHit(day: day, start: span.start, end: span.end, kind: kind, app: span.app,
                                                       bundleID: span.bundleID, title: span.title, total: span.duration))
                    }
                }
            }
            grouped(record.windows, kind: .window)
            grouped(record.teamViewer, kind: .teamViewer)
            grouped(record.calls, kind: .call)
            for clip in record.clips {
                guard let text = clip.text, matches(text + " " + clip.app, words: words) else { continue }
                found.append(TimelineSearchHit(day: day, start: clip.time, end: clip.time, kind: .clip, app: clip.app,
                                               title: text, total: 0))
            }
            hits += found.sorted { $0.start < $1.start }
        }
        return hits
    }

    /// Vensters die samen minstens `minimum` open stonden. Hetzelfde venster na een onderbreking van hooguit `bridge`
    /// telt als één sessie (even je mail tussendoor breekt een TeamViewer-sessie niet).
    public static func sessions(_ spans: [TimelineSpan], minimum: TimeInterval = 600,
                                bridge: TimeInterval = 180) -> [TimelineSession] {
        var open: [String: TimelineSession] = [:]
        var done: [TimelineSession] = []
        for span in spans.sorted(by: { $0.start < $1.start }) {
            if var session = open[span.key], span.start.timeIntervalSince(session.end) <= bridge {
                session.end = max(session.end, span.end)
                session.input += span.inputDuration
                open[span.key] = session
            } else {
                if let previous = open[span.key] { done.append(previous) }
                open[span.key] = TimelineSession(start: span.start, end: span.end, app: span.app,
                                                 bundleID: span.bundleID, title: span.title, input: span.inputDuration)
            }
        }
        done += open.values
        return done.filter { $0.duration >= minimum }.sorted { $0.start < $1.start }
    }

    // MARK: Klembord

    public enum ClipKind: Equatable, Sendable {
        /// Niet bewaren (vluchtig of door een programma gemaakt).
        case skip
        /// Wel tonen dat er iets gekopieerd is, niet wat.
        case concealed
        case normal
    }

    /// Markeringen van nspasteboard.org die wachtwoordbeheerders en klembordprogramma's meegeven.
    public static func clipKind(types: [String]) -> ClipKind {
        let set = Set(types)
        if set.contains("org.nspasteboard.TransientType") || set.contains("org.nspasteboard.AutoGeneratedType")
            || set.contains("de.petermaurer.TransientPasteboardType") { return .skip }
        if set.contains("org.nspasteboard.ConcealedType") || set.contains("com.agilebits.onepassword") { return .concealed }
        return .normal
    }

    /// De eerste regel met tekst, zonder dubbele spaties, hooguit 120 tekens.
    public static func preview(_ text: String) -> String? {
        guard let line = text.split(whereSeparator: \.isNewline)
            .map({ $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") })
            .first(where: { !$0.isEmpty }) else { return nil }
        return line.count > 120 ? String(line.prefix(119)) + "…" : line
    }

    // MARK: Vensters

    /// Titel zonder wat er niet toe doet: richtingstekens, "— Bewerkt", een sterretje voor niet bewaard, en in Mail
    /// het aantal berichten achter het onderwerp.
    public static func cleanTitle(_ title: String, bundleID: String) -> String {
        var text = title.replacingOccurrences(of: "\u{200E}", with: "").replacingOccurrences(of: "\u{200F}", with: "")
        text = text.replacing(#/\s?[-–—]\s?(Edited|Bewerkt|Gewijzigd)$/#, with: "")
            .replacing(#/^(Edited|Bewerkt|Gewijzigd)\s?[-–—]\s?/#, with: "")
            .replacing(#/\*$/#, with: "")
        if bundleID == "com.apple.mail" || bundleID == "com.freron.MailMate" {
            text = text.replacing(#/\s?\(\d[^()]+\)$/#, with: "")
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// Wat voor sessie: de beheerportalen van Microsoft en Google bij naam, anders de app.
    public static func kind(app: String, title: String) -> String {
        let lower = title.lowercased()
        if ["microsoft 365", "admin.microsoft", "entra", "intune", "exchange admin"].contains(where: { lower.contains($0) }) {
            return "Microsoft 365"
        }
        if ["google admin", "admin.google"].contains(where: { lower.contains($0) }) { return "Google Workspace" }
        return app
    }

    /// Vaste kleur per naam (niet `hashValue`: die verschilt per start van de app).
    public static func colorIndex(for name: String, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let sum = ClientList.key(name).unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value }
        return Int(sum % UInt32(count))
    }
}

/// Klant raden bij vensters, sessies en gesprekken. Eén keer opgebouwd uit de klantenlijst en het adresboek, zodat een
/// dag met honderden titels niet voor elke titel alle contacten langs hoeft.
public struct TimelineClients: Sendable {
    private struct Named: Sendable {
        var key: String
        var name: String
        var organization: String
    }

    private let domainMap: [String: String]
    /// Klantnaam (gevouwen) → naam in de lijst, op het eerste woord.
    private let clients: [String: [Named]]
    private let clientNames: [String: String]
    /// Personen met een bedrijf, op het eerste woord van hun naam.
    private let people: [String: [Named]]
    /// Voornaam → wie zo heet (met bedrijf).
    private let given: [String: [Named]]
    /// Laatste negen cijfers → persoon met bedrijf.
    private let phones: [String: Named]
    /// Laatste negen cijfers → naam, van iedereen in het adresboek (ook zonder bedrijf).
    private let phoneNames: [String: String]

    public init(clients records: [ClientRecord], domainMap: [String: String], contacts: [ABContact]) {
        self.domainMap = domainMap
        let active = records.filter { !$0.isInactive }
        clientNames = Dictionary(active.map { (ClientList.key($0.name), $0.name) }, uniquingKeysWith: { first, _ in first })
        clients = Dictionary(grouping: active.map { Named(key: ClientList.key($0.name), name: $0.name, organization: $0.name) }
            .filter { $0.key.count >= 4 }, by: { Self.firstWord($0.key) })
        let withOrganization = contacts.filter { !$0.organization.isEmpty && !$0.fullName.isEmpty }
        people = Dictionary(grouping: withOrganization.filter { $0.familyName.count >= 2 }
            .map { Named(key: ClientList.key($0.fullName), name: $0.fullName, organization: $0.organization) },
            by: { Self.firstWord($0.key) })
        given = Dictionary(grouping: withOrganization.filter { $0.givenName.count >= 3 }
            .map { Named(key: ClientList.key($0.givenName), name: $0.fullName, organization: $0.organization) },
            by: \.key)
        var phones: [String: Named] = [:]
        for contact in withOrganization {
            for phone in contact.phones {
                let digits = String(phone.value.filter(\.isNumber).suffix(9))
                if digits.count == 9, phones[digits] == nil {
                    phones[digits] = Named(key: digits, name: contact.displayName, organization: contact.organization)
                }
            }
        }
        self.phones = phones
        var phoneNames: [String: String] = [:]
        for contact in contacts where !contact.displayName.isEmpty {
            for phone in contact.phones {
                let digits = String(phone.value.filter(\.isNumber).suffix(9))
                if digits.count == 9, phoneNames[digits] == nil { phoneNames[digits] = contact.displayName }
            }
        }
        self.phoneNames = phoneNames
    }

    /// De klant bij een venstertitel (of TeamViewer-naam): eerst een domein of mailadres, dan de naam van een klant,
    /// dan een persoon uit het adresboek met een bedrijf. `looseNames`: ook alleen een voornaam ("Laptop Mila"), als
    /// iedereen met die voornaam bij hetzelfde bedrijf hoort. `nameVia`: hoe een gevonden klantnaam heet.
    public func guess(_ text: String, looseNames: Bool = false, nameVia: String = "venstertitel") -> TimelineGuess? {
        for match in text.matches(of: #/[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+/#) {
            var host = match.output.lowercased()
            guard host.split(separator: ".").last?.allSatisfy(\.isLetter) == true else { continue }
            while host.contains(".") {
                if let client = domainMap[host] { return TimelineGuess(client: client, via: "domein \(match.output.lowercased())") }
                host = String(host.drop { $0 != "." }.dropFirst())
            }
        }
        let folded = ClientList.fold(text)
        let words = Set(folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        if let client = best(in: clients, words: words, folded: folded) {
            return TimelineGuess(client: client.name, via: nameVia)
        }
        if let person = best(in: people, words: words, folded: folded) {
            return TimelineGuess(client: clientName(person.organization), via: "adresboek: \(person.name)")
        }
        guard looseNames else { return nil }
        for word in words.sorted() {
            guard let group = given[word], Set(group.map { ClientList.key($0.organization) }).count == 1,
                  let person = group.first else { continue }
            let names = Set(group.map(\.name))
            return TimelineGuess(client: clientName(person.organization),
                                 via: "adresboek: " + (names.count == 1 ? person.name : String(person.name.split(separator: " ")[0])))
        }
        return nil
    }

    /// Wie dat nummer heeft in het adresboek.
    public func person(number: String) -> String? { phoneNames[String(number.filter(\.isNumber).suffix(9))] }

    /// De klant bij een telefoonnummer: de persoon met dat nummer (laatste negen cijfers) en zijn bedrijf.
    public func guess(number: String) -> TimelineGuess? {
        phones[String(number.filter(\.isNumber).suffix(9))]
            .map { TimelineGuess(client: clientName($0.organization), via: "nummer van \($0.name)") }
    }

    /// De langste naam die als hele woorden in de titel staat.
    private func best(in index: [String: [Named]], words: Set<String>, folded: String) -> Named? {
        words.flatMap { index[$0] ?? [] }
            .filter { Self.containsWord(folded, $0.key) }
            .max { $0.key.count != $1.key.count ? $0.key.count < $1.key.count : $0.name > $1.name }
    }

    /// Het bedrijf zoals het in de klantenlijst heet, anders zoals in het adresboek.
    private func clientName(_ organization: String) -> String {
        clientNames[ClientList.key(organization)] ?? organization
    }

    private static func firstWord(_ key: String) -> String {
        String(key.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).first ?? "")
    }

    /// `word` staat als heel woord (of hele woorden) in `text`; beide al gevouwen.
    private static func containsWord(_ text: String, _ word: String) -> Bool {
        guard !word.isEmpty else { return false }
        var searchRange = text.startIndex..<text.endIndex
        while let found = text.range(of: word, range: searchRange) {
            let before = found.lowerBound == text.startIndex ? nil : text[text.index(before: found.lowerBound)]
            let after = found.upperBound == text.endIndex ? nil : text[found.upperBound]
            if !(before?.isLetter ?? false) && !(before?.isNumber ?? false)
                && !(after?.isLetter ?? false) && !(after?.isNumber ?? false) {
                return true
            }
            searchRange = found.upperBound..<text.endIndex
        }
        return false
    }
}
