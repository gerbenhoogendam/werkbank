import AppKit
import Contacts
import Observation
import SwiftData
import SwiftUI
import WerkbankCore

/// Wat het zoekveld vindt.
enum SearchKind: String, CaseIterable, Identifiable {
    case contact, task, subtask, mail, time, event, timeline

    var id: String { rawValue }

    var plural: String {
        switch self {
        case .contact: "Contacten"
        case .task: "Taken"
        case .subtask: "Subtaken"
        case .mail: "Mail"
        case .time: "Tijd"
        case .event: "Afspraken"
        case .timeline: "Tijdlijn"
        }
    }

    var singular: String {
        switch self {
        case .contact: "Contact"
        case .task: "Taak"
        case .subtask: "Subtaak"
        case .mail: "Mail"
        case .time: "Tijd schrijven"
        case .event: "Afspraak"
        case .timeline: "Tijdlijn"
        }
    }

    var symbol: String {
        switch self {
        case .contact: "person.crop.circle"
        case .task: "checkmark.circle"
        case .subtask: "checklist"
        case .mail: "envelope"
        case .time: "clock"
        case .event: "calendar"
        case .timeline: "calendar.day.timeline.left"
        }
    }

    /// De kleuren van Glas (`GlasEventPalette`): elke soort herkenbaar aan zijn tint.
    var tint: Color {
        switch self {
        case .contact: Color(red: 10 / 255, green: 132 / 255, blue: 1)
        case .task, .subtask: Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)
        case .mail: Color(red: 191 / 255, green: 90 / 255, blue: 242 / 255)
        case .time: Color(red: 1, green: 107 / 255, blue: 61 / 255)
        case .event: Color(red: 1, green: 55 / 255, blue: 95 / 255)
        case .timeline: Color(red: 94 / 255, green: 92 / 255, blue: 230 / 255)
        }
    }
}

enum SearchAction {
    case card(UUID)
    case timeEntry(UUID)
    case event(AgendaEvent)
    case mail(MailRef)
    case contact(String)
    /// Een moment in de tijdlijn: die dag, dat tijdstip.
    case timeline(Date)
    case none
}

struct SearchHit: Identifiable {
    let id: String
    let kind: SearchKind
    let title: String
    let detail: String
    var trailing: String?
    let score: Int
    let action: SearchAction
}

/// Het zoekveld in de balk en de zoekmodus: fuzzy over contacten, taken, subtaken, uren en afspraken (lokaal,
/// `FuzzyMatch`), mail via Gmail. Tab zet het veld op mail alleen (de Gmail-zoektaal, zoals in de mailmodus).
@MainActor
@Observable
final class SearchStore {
    static let shared = SearchStore()

    var text = "" { didSet { if text != oldValue { schedule() } } }
    /// Eén soort (een chip), of alles.
    var filter: SearchKind? { didSet { selection = nil } }
    /// Tab: alleen mail, met de Gmail-zoektaal.
    var mailOnly = false { didSet { if mailOnly != oldValue { filter = nil; if !mailOnly { mailDirection = .all }; schedule() } } }
    /// Woorden met een min ervoor ("-wifi" en een spatie): treffers met dat woord vallen weg. Chips in het veld.
    var excluded: [String] = [] { didSet { if excluded != oldValue { schedule() } } }
    /// Eerst een klant (zoals bij Tijd schrijven, met Tab of een spatie): alleen wat bij die klant hoort.
    var client: ClientRecord? { didSet { if client != oldValue { schedule() } } }
    /// Boven de mail: alles, alleen van of alleen naar (de klant, of anders het zoekwoord).
    var mailDirection: MailDirection = .all { didSet { if mailDirection != oldValue { schedule() } } }
    enum MailDirection: CaseIterable { case all, from, to }
    /// Mailboxen die uit staan bij het zoeken in mail; standaard zoekt het in alle.
    var mailboxesOff: Set<String> = [] { didSet { if mailboxesOff != oldValue { schedule() } } }
    var searchedMailboxes: [String] { GmailSession.shared.accounts.filter { !mailboxesOff.contains($0) } }
    /// Het veld in de balk heeft de focus.
    var fieldActive = false
    /// De zoekmodus over het hele venster.
    private(set) var modeOpen = false
    /// Verhoogt om het veld (in de balk of de zoekmodus) de focus te geven.
    private(set) var focusRequest = 0
    /// Met ↑↓ gekozen: alleen dan opent ↩ een treffer, anders zoekt ↩.
    var selection: String?
    /// Onder de muis: alleen oplichten (klikken opent).
    var hovered: String?

    private(set) var localHits: [SearchHit] = []
    private(set) var mailHits: [SearchHit] = []
    private(set) var mailLoading = false
    /// Gmail heeft nog een bladzijde: onderaan de lijst zoekt het verder (`loadMoreMail`).
    private(set) var mailHasMore = false
    @ObservationIgnored private var mailNext: (q: String, form: MailSearchForm, pages: [String?: String], items: [GmailMailItem])?
    @ObservationIgnored private var moreTask: Task<Void, Never>?

    /// Openen vanuit het zoeken: het bord en Tijd schrijven kijken hiernaar.
    var cardToOpen: UUID?
    var entryToShow: UUID?

    @ObservationIgnored var context: ModelContext?
    @ObservationIgnored private var localTask: Task<Void, Never>?
    @ObservationIgnored private var mailTask: Task<Void, Never>?
    @ObservationIgnored private var contacts: [ContactEntry]?
    @ObservationIgnored private var fromBook: (count: Int, list: [ContactEntry])?
    @ObservationIgnored private var suggestionCache: (key: String, list: [ClientRecord])?
    @ObservationIgnored private var colleagueCache: (key: String, list: [String])?
    @ObservationIgnored private var colleagueList: (key: Int, list: [String])?

    /// De zoektekst zonder de woorden met een min (die zijn `exclusions`, ook voordat ze een chip zijn).
    var query: String { Self.tokens(text).filter { !Self.isExclusion($0) }.joined(separator: " ") }

    /// Wat eruit moet: de chips en een min-woord dat nog getypt wordt.
    var exclusions: [String] { excluded + Self.tokens(text).filter(Self.isExclusion).map { String($0.dropFirst()) } }

    private static func tokens(_ text: String) -> [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }
    private static func isExclusion(_ token: String) -> Bool { token.count > 1 && token.hasPrefix("-") }

    /// Spatie na "-woord": dat woord wordt een chip (zonder woord) en verdwijnt uit de tekst.
    @discardableResult
    func acceptExclusion() -> Bool {
        guard !text.hasSuffix(" "), let last = Self.tokens(text).last, Self.isExclusion(last) else { return false }
        let word = String(last.dropFirst())
        text = String(text.dropLast(last.count))
        if !excluded.contains(where: { $0.caseInsensitiveCompare(word) == .orderedSame }) { excluded.append(word) }
        return true
    }

    /// Er wordt gezocht: een zoekwoord of een gekozen klant.
    var isSearching: Bool { !query.isEmpty || client != nil }

    /// Klanten bij het eerste woord dat je tikt (nog geen klant gekozen, nog geen spatie).
    var clientSuggestions: [ClientRecord] {
        // Klantversie: geen klanten.
        guard !Klantversie.aan, client == nil, query.count >= 2, !query.contains(" ") else { return [] }
        // Eén keer per zoekwoord: dit wordt in elke weergave van het zoeken gevraagd (de toetsen onderaan, de
        // suggesties) en zoekt zonder treffer in alle bedrijven van het adresboek (gemeten: seconden per zoekopdracht).
        let directory = ClientDirectory.shared
        let key = "\(query)|\(directory.records.count)"
        if let suggestionCache, suggestionCache.key == key { return suggestionCache.list }
        // Alleen klanten met een woord dat zo begint ("pv" is geen "Opvoedhulp").
        let typed = query.lowercased()
        let list = directory.suggestions(for: query, known: [], limit: 8)
            .filter { $0.name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains { $0.hasPrefix(typed) } }
            .prefix(3).map { $0 }
        suggestionCache = (key, list)
        return list
    }

    /// Collega's bij het eerste woord: een bekend adres op het domein van je eigen mailboxen dat zo begint
    /// ("pv" → pv@ je domein), uit wie je mailde, Contacten en de mailboxen zelf. Geen vaste lijst: niets in de code.
    var colleagueSuggestions: [String] {
        guard !Klantversie.aan, client == nil, query.count >= 2, !query.contains(" "), !query.contains("@"),
              !query.contains(":"), !TestMode.isOn else { return [] }
        let typed = query.lowercased()
        let known = colleagueAddresses()
        if let colleagueCache, colleagueCache.key == typed + "|\(known.count)" { return colleagueCache.list }
        let list = known.filter { $0.hasPrefix(typed) }
            .sorted { ($0.hasPrefix(typed + "@") ? 0 : 1, $0) < ($1.hasPrefix(typed + "@") ? 0 : 1, $1) }
            .prefix(3).map { $0 }
        colleagueCache = (typed + "|\(known.count)", list)
        return list
    }

    private func colleagueAddresses() -> [String] {
        let candidates = AddressBook.shared.candidates()
        let key = candidates.count + GmailSession.shared.accounts.count * 1_000_000
        if let colleagueList, colleagueList.key == key { return colleagueList.list }
        let accounts = GmailSession.shared.accounts.map { $0.lowercased() }
        let personal: Set<String> = ["gmail.com", "googlemail.com", "icloud.com", "me.com", "outlook.com", "hotmail.com", "live.nl"]
        let domains = Set(accounts.compactMap { $0.split(separator: "@").last.map(String.init) }).subtracting(personal)
        guard !domains.isEmpty else { return [] }
        let all = Set(accounts + candidates.map(\.address))
        let list = all.filter { address in domains.contains { address.hasSuffix("@" + $0) } }.map { $0 }
        colleagueList = (key, list)
        return list
    }

    /// Tab: de eerste suggestie (een collega gaat voor een klant). Een collega wordt het zoekwoord (zijn adres).
    @discardableResult
    func acceptSuggestion() -> Bool {
        if let address = colleagueSuggestions.first {
            text = address
            return true
        }
        return acceptClient(prefixOnly: false)
    }

    /// Tab (altijd) of spatie (alleen als een woord van de naam zo begint): de eerste suggestie wordt de klant en het
    /// veld is leeg voor het zoekwoord.
    @discardableResult
    func acceptClient(prefixOnly: Bool) -> Bool {
        guard let first = clientSuggestions.first else { return false }
        let typed = query.lowercased()
        if prefixOnly, !first.name.lowercased().split(separator: " ").contains(where: { $0.hasPrefix(typed) }) { return false }
        text = ""
        client = first
        return true
    }

    /// Alles op volgorde van treffer, met het filter toegepast.
    var hits: [SearchHit] {
        let all = mailOnly ? mailHits : (localHits + mailHits).sorted { $0.score > $1.score }
        guard let filter else { return all }
        return all.filter { $0.kind == filter }
    }

    func count(_ kind: SearchKind) -> Int { (localHits + mailHits).filter { $0.kind == kind }.count }

    var totalCount: Int { mailOnly ? mailHits.count : localHits.count + mailHits.count }

    var selectedHit: SearchHit? { hits.first { $0.id == selection } }

    // MARK: Openen en sluiten

    func openMode() {
        modeOpen = true
        focusRequest += 1
        if isSearching { schedule() }
    }

    func closeMode() {
        modeOpen = false
    }

    /// Esc: eerst de zoekmodus dicht, dan het veld leeg.
    func cancel() {
        if modeOpen { closeMode(); return }
        text = ""
        excluded = []
        mailOnly = false
        filter = nil
        client = nil
        mailDirection = .all
        mailboxesOff = []
    }

    func focusField() { focusRequest += 1 }

    /// Het kruisje: tekst, soort en Mail weg.
    func clear() {
        text = ""
        excluded = []
        mailOnly = false
        filter = nil
        client = nil
        mailDirection = .all
        mailboxesOff = []
    }

    func moveSelection(_ step: Int) {
        let list = hits
        guard !list.isEmpty else { return }
        let index = list.firstIndex { $0.id == selection } ?? (step > 0 ? -1 : 0)
        selection = list[max(0, min(list.count - 1, index + step))].id
    }

    /// Tab: wisselen tussen alles en alleen mail.
    func toggleMail() { mailOnly.toggle() }

    /// Tab: Alles → Mail → Contacten → Afspraken → Tijd schrijven → Alles; ⇧Tab terug.
    func cycleSection(_ step: Int) {
        // Klantversie: geen Tijd schrijven.
        let order: [SearchKind?] = [nil, .mail, .contact, .event] + (Klantversie.aan ? [] : [.time, .timeline])
        let index = order.firstIndex(of: mailOnly ? .mail : filter) ?? 0
        let next = order[(index + step + order.count) % order.count]
        mailOnly = next == .mail
        filter = next == .mail ? nil : next
    }

    func open(_ hit: SearchHit) {
        switch hit.action {
        case .card(let id):
            WindowRouter.show(mail: false)
            cardToOpen = id
        case .timeEntry(let id):
            WindowRouter.show(mail: false)
            entryToShow = id
        case .event(let event):
            PanelStore.shared.open(.event(event))
        case .mail(let ref):
            PanelStore.shared.open(.mail(ref))
        case .contact(let identifier):
            // In het eigen adresboek (⌘5), niet in Contacten van macOS.
            let nav = AddressBookNavigation.shared
            nav.tab = .contacts
            nav.book = nil
            nav.group = nil
            nav.selectedID = identifier
            AddressBookStore.shared.loadIfNeeded()
            if WindowViews.shared.addressBook != WindowViews.shared.here { WindowRouter.showAddressBook() }
        case .timeline(let time):
            WindowRouter.showTimeline(on: time, at: time)
        case .none:
            AppState.shared.announce("Testmodus: \(hit.title)")
        }
        closeMode()
        text = ""
        excluded = []
        mailOnly = false
        filter = nil
        client = nil
        mailDirection = .all
        mailboxesOff = []
        fieldActive = false
    }

    /// ⌘↩ met mail alleen: de zoekopdracht in de mailmodus.
    func openInMailMode() {
        var q = query
        if let client { q = (q + " " + Self.clientTerms(client)).trimmingCharacters(in: .whitespaces) }
        q = ([q] + exclusions.map { "-" + $0 }).filter { !$0.isEmpty }.joined(separator: " ")
        var form = MailSearchForm()
        form.words = q
        let mailboxes = searchedMailboxes
        closeMode()
        text = ""
        excluded = []
        client = nil
        mailOnly = false
        mailboxesOff = []
        WindowRouter.show(mail: true)
        MailModeStore.shared.applySearch(form, mailboxes: mailboxes)
    }

    // MARK: Zoeken

    private func schedule() {
        localTask?.cancel()
        mailTask?.cancel()
        moreTask?.cancel()
        moreTask = nil
        mailNext = nil
        mailHasMore = false
        selection = nil
        let q = query
        let client = client, direction = mailDirection, without = exclusions, mailboxes = searchedMailboxes
        guard !q.isEmpty || client != nil else {
            localHits = []
            mailHits = []
            mailLoading = false
            fromBook = nil   // een gewijzigde kaart komt bij de volgende zoekopdracht mee
            return
        }
        localTask = Task {
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            guard !mailOnly else { localHits = []; return }
            let found = await searchLocal(q, client: client, without: without)
            // Intussen verder getypt: dat zoekt zelf opnieuw.
            guard !Task.isCancelled else { return }
            localHits = found
        }
        mailLoading = true
        mailTask = Task {
            try? await Task.sleep(for: .milliseconds(TestMode.isOn ? 120 : 450))
            guard !Task.isCancelled else { return }
            // In het veld in de balk zes; in de zoekmodus alles van de eerste bladzijde van Gmail, en verder bij scrollen.
            let found = await searchMail(q, client: client, direction: direction, without: without, mailboxes: mailboxes)
            guard !Task.isCancelled else { return }
            let all = modeOpen || mailOnly
            mailHits = Self.mailHits(all ? found.items : Array(found.items.prefix(6)), q: q)
            if all, let form = found.form, !found.pages.isEmpty {
                mailNext = (q, form, found.pages, found.items)
                mailHasMore = true
            }
            mailLoading = false
        }
    }

    /// De volgende bladzijde van Gmail achter de mail die er staat (onderaan de lijst in de zoekmodus).
    func loadMoreMail() {
        guard moreTask == nil, let next = mailNext else { return }
        moreTask = Task {
            let more = await MailModeStore.shared.searchPreviewMore(next.form, pages: next.pages, after: next.items)
            guard !Task.isCancelled else { return }
            mailHits = Self.mailHits(more.items, q: next.q)
            mailNext = more.pages.isEmpty ? nil : (next.q, next.form, more.pages, more.items)
            mailHasMore = mailNext != nil
            moreTask = nil
        }
    }

    /// Zonder zoekwoord (alleen een klant) telt alles van die klant even zwaar.
    private func match(_ q: String, title: String, other: [String]) -> Int? {
        q.isEmpty ? 0 : FuzzyMatch.best(q, title: title, other: other)
    }

    private func searchLocal(_ q: String, client: ClientRecord?, without: [String]) async -> [SearchHit] {
        var hits: [SearchHit] = []
        /// Geen van de min-woorden staat erin.
        func kept(_ texts: String?...) -> Bool {
            without.isEmpty || !texts.contains { text in without.contains { text?.localizedStandardContains($0) == true } }
        }
        let name = client?.name.lowercased()
        func belongs(_ label: String?) -> Bool { name == nil || label?.lowercased() == name }
        func mentions(_ texts: String?...) -> Bool {
            guard let name else { return true }
            return texts.contains { $0?.lowercased().contains(name) == true }
        }
        if let context {
            let cards = (try? context.fetch(FetchDescriptor<TodoCard>())) ?? []
            let titles = Dictionary(cards.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
            let clientOf = Dictionary(cards.map { ($0.id, $0.clientLabel) }, uniquingKeysWith: { a, _ in a })
            for card in cards where belongs(card.clientLabel) && kept(card.title, card.clientLabel, card.notes, card.senderLine) {
                guard let score = match(q, title: card.title,
                                                  other: [card.clientLabel ?? "", card.notes, card.senderLine ?? ""]) else { continue }
                let place = card.completedAt != nil ? "Afgerond" : card.column.title
                let detail = [place, card.clientLabel].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                hits.append(SearchHit(id: "card-\(card.id)", kind: .task, title: card.title, detail: detail,
                                      score: score - (card.completedAt != nil ? 300 : 0), action: .card(card.id)))
            }
            for subtask in (try? context.fetch(FetchDescriptor<Subtask>())) ?? [] where belongs(clientOf[subtask.cardID] ?? nil) {
                guard kept(subtask.title), let score = q.isEmpty ? 0 : FuzzyMatch.score(q, in: subtask.title),
                      let parent = titles[subtask.cardID] else { continue }
                hits.append(SearchHit(id: "sub-\(subtask.id)", kind: .subtask, title: subtask.title,
                                      detail: "in \(parent)", score: score - (subtask.isDone ? 200 : 0),
                                      action: .card(subtask.cardID)))
            }
            // Klantversie: geen Tijd schrijven.
            let entries = Klantversie.aan ? [] : (try? context.fetch(FetchDescriptor<TimeEntry>())) ?? []
            for entry in entries where belongs(entry.client) && kept(entry.title, entry.client, entry.workDescription) {
                guard let score = match(q, title: entry.title, other: [entry.client, entry.workDescription]) else { continue }
                let date = (entry.firstStart ?? entry.createdAt).formatted(.dateTime.day().month(.abbreviated)
                    .locale(Locale(identifier: "nl_NL")))
                hits.append(SearchHit(id: "time-\(entry.id)", kind: .time, title: entry.title,
                                      detail: [entry.client, date].filter { !$0.isEmpty }.joined(separator: " · "),
                                      trailing: "\(Billing.formatHours(TimerService.billedHours(entry))) u",
                                      score: score - (entry.isWritten ? 150 : 0), action: .timeEntry(entry.id)))
            }
        }
        // Vanaf het begin van vandaag: dezelfde periode bij elke toets, zodat hij uit het geheugen van de agenda komt
        // (met `now` was het elke toets een nieuwe vraag aan EventKit op de hoofddraad).
        let today = Calendar.current.startOfDay(for: Date())
        // Twee jaar terug en een half jaar vooruit; de eerste keer buiten de hoofddraad (dat kost een paar seconden). Wat
        // er dan al is, komt alvast in beeld.
        let from = today.addingTimeInterval(-730 * 86400), to = today.addingTimeInterval(180 * 86400)
        if !Task.isCancelled, !CalendarService.shared.isReady(from: from, to: to, hiddenCalendarIDs: []) { localHits = hits }
        let events = await CalendarService.shared.eventsInBackground(from: from, to: to, hiddenCalendarIDs: [])
        var found: [(event: AgendaEvent, score: Int)] = []
        for event in events where mentions(event.title, event.location) && kept(event.title, event.location) {
            guard let score = match(q, title: event.title, other: [event.location ?? ""]) else { continue }
            found.append((event, score))
        }
        // Nieuwste bovenaan: op datum. In de gemengde lijst onder de beste andere treffers (er zijn er vaak honderden).
        let best = found.map(\.score).max() ?? 0
        for (index, item) in found.sorted(by: { $0.event.start > $1.event.start }).enumerated() {
            let event = item.event
            let when = event.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()
                .locale(Locale(identifier: "nl_NL")))
            let time = event.isAllDay ? "hele dag" : DutchDate.range(event.start, event.end)
            hits.append(SearchHit(id: "event-\(event.id)", kind: .event, title: event.title,
                                  detail: "\(when) · \(time)", score: best - 250 - index, action: .event(event)))
        }
        // Wat de tijdlijn vastlegde (vensters en tabbladen, sessies, gesprekken, klembord), onder de rest. Hetzelfde
        // venster op meer dagen één keer: de laatste dag, met hoeveel dagen (de tijdlijn zelf toont ze allemaal).
        // Met een klant: wat die naam noemt. Klantversie: geen tijdlijn.
        if !Klantversie.aan {
            let words = ([q, client?.name ?? ""] + without.map { "-" + $0 }).filter { !$0.isEmpty }.joined(separator: " ")
            var seen: [String: Int] = [:]
            var newest: [TimelineSearchHit] = []
            for hit in await TimelineStore.shared.search(words) {
                let key = hit.kind == .clip ? hit.id : "\(hit.kind)|\(hit.app)|\(hit.title)"
                if seen[key] == nil { newest.append(hit) }
                seen[key, default: 0] += 1
            }
            for hit in newest.prefix(60) {
                let title = hit.title.isEmpty ? hit.app : hit.title
                let key = hit.kind == .clip ? hit.id : "\(hit.kind)|\(hit.app)|\(hit.title)"
                let more = (seen[key] ?? 1) > 1 ? "\(seen[key] ?? 1) dagen" : ""
                let days = Int(today.timeIntervalSince(hit.day) / 86400)
                let score = (q.isEmpty ? 0 : FuzzyMatch.best(q, title: title, other: [hit.app]) ?? 0) - 300 - days * 5
                let when = TimelineFormat.day(hit.day) + " · " + TimelineFormat.time(hit.start)
                let what: String = switch hit.kind {
                case .window: hit.title.isEmpty ? "" : hit.app
                case .teamViewer: "TeamViewer"
                case .call: hit.app == "Bellen" ? "Gesprek" : "Gesprek · " + hit.app
                case .clip: "Gekopieerd"
                }
                hits.append(SearchHit(id: "timeline-\(hit.id)", kind: .timeline, title: title,
                                      detail: [when, what, more].filter { !$0.isEmpty }.joined(separator: " · "),
                                      trailing: hit.total >= 60 ? TimelineFormat.duration(hit.total) : nil,
                                      score: score, action: .timeline(hit.start.addingTimeInterval(1))))
            }
        }
        let domains = Set(client?.domains.map { $0.lowercased() } ?? [])
        for contact in await loadContacts() {
            let domain = contact.email.split(separator: "@").last.map { $0.lowercased() } ?? ""
            guard belongs(contact.organization) || domains.contains(domain),
                  kept(contact.name, contact.organization, contact.email) else { continue }
            guard let score = match(q, title: contact.name, other: [contact.organization, contact.email]) else { continue }
            let detail = [contact.organization, contact.email.isEmpty ? contact.phone : contact.email]
                .filter { !$0.isEmpty }.joined(separator: " · ")
            hits.append(SearchHit(id: "contact-\(contact.id)", kind: .contact, title: contact.name, detail: detail,
                                  score: score + 20, action: TestMode.isOn ? .none : .contact(contact.id)))
        }
        // Per soort hooguit 30, zodat één soort de rest niet wegdrukt. Afspraken allemaal: die staan op datum, en met
        // een grens vielen de terugkerende van de komende maanden over het verleden heen.
        var perKind: [SearchKind: Int] = [:]
        return hits.sorted { $0.score > $1.score }.filter { hit in
            perKind[hit.kind, default: 0] += 1
            return hit.kind == .event || perKind[hit.kind]! <= 30
        }
    }

    /// Gmail-zoektaal voor "van of aan de klant": de domeinen, of anders de naam.
    static func clientTerms(_ client: ClientRecord) -> String {
        let domains = client.domains.filter { !$0.isEmpty && !$0.contains(" ") }
        guard !domains.isEmpty else { return "\"\(client.name)\"" }
        return "{" + ["from", "to", "cc"].flatMap { field in domains.map { "\(field):\($0)" } }.joined(separator: " ") + "}"
    }

    /// De mail bij de zoekopdracht (de eerste bladzijde van Gmail, uit alle mailboxen), met wat nodig is om verder te
    /// bladeren.
    private func searchMail(_ q: String, client: ClientRecord?, direction: MailDirection, without: [String],
                            mailboxes: [String])
        async -> (items: [GmailMailItem], form: MailSearchForm?, pages: [String?: String]) {
        if TestMode.isOn {
            // Testmail heeft geen ontvangers: Naar vindt niets, Van kijkt naar de afzender.
            let items = TestSearchData.mail.filter { item in
                let sender = item.fromName ?? ""
                if without.contains(where: { "\(sender) \(item.subject) \(item.snippet)".localizedStandardContains($0) }) { return false }
                if let client, !"\(sender) \(item.subject) \(item.snippet)".localizedCaseInsensitiveContains(client.name) { return false }
                switch direction {
                case .to: return false
                case .from where client == nil: return q.isEmpty || sender.localizedCaseInsensitiveContains(q)
                default: return q.isEmpty || FuzzyMatch.best(q, title: item.subject, other: [sender, item.snippet]) != nil
                }
            }
            return (items, nil, [:])
        }
        guard !mailboxes.isEmpty else { return ([], nil, [:]) }
        var form = MailSearchForm()
        let domains = (client?.domains ?? []).filter { !$0.isEmpty && !$0.contains(" ") }.joined(separator: ", ")
        switch (direction, client) {
        case (.all, let client?): form.words = q + " " + Self.clientTerms(client)
        case (.all, nil): form.words = q
        case (.from, let client?): form.words = q; if domains.isEmpty { form.words += " \"\(client.name)\"" } else { form.from = domains }
        case (.to, let client?): form.words = q; if domains.isEmpty { form.words += " \"\(client.name)\"" } else { form.to = domains }
        case (.from, nil): form.from = q
        case (.to, nil): form.to = q
        }
        // Gmail kent "-woord" zelf: zonder dat woord.
        form.words = ([form.words] + without.map { "-" + $0 }).filter { !$0.isEmpty }.joined(separator: " ")
        let found = await MailModeStore.shared.searchPreview(form, mailboxes: mailboxes)
        return (found.items, form, found.pages)
    }

    private static func mailHits(_ items: [GmailMailItem], q: String) -> [SearchHit] {
        let gmail = GmailSession.shared
        return items.enumerated().map { offset, item in
            let score = FuzzyMatch.best(q, title: item.fromName ?? "", other: [item.subject, item.snippet]) ?? 0
            let date = item.date?.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "nl_NL"))) ?? ""
            let ref = MailRef(messageID: item.id, threadID: item.threadID, subject: item.subject, fromName: item.fromName,
                              fromAddress: item.fromAddress, account: gmail.account(for: item.id))
            return SearchHit(id: "mail-\(item.id)", kind: .mail, title: item.subject.isEmpty ? "(geen onderwerp)" : item.subject,
                             detail: [item.fromName ?? item.fromAddress ?? "", item.snippet].filter { !$0.isEmpty }
                                .joined(separator: " · "),
                             trailing: date, score: score - 50 - offset * 5,
                             action: TestMode.isOn ? .none : .mail(ref))
        }
    }

    private func loadContacts() async -> [ContactEntry] {
        if let contacts { return contacts }
        if TestMode.isOn {
            contacts = TestSearchData.contacts
            return TestSearchData.contacts
        }
        // Heeft het adresboek ze al in het geheugen, dan niet nog eens alle contacten uit Contacten lezen.
        let book = AddressBookStore.shared.contacts
        if !book.isEmpty {
            // Eén keer omzetten zolang het adresboek hetzelfde aantal kaarten heeft (niet bij elke toets).
            if let fromBook, fromBook.count == book.count { return fromBook.list }
            let list = book.map {
                ContactEntry(id: $0.id, name: $0.fullName.isEmpty ? $0.organization : $0.fullName, organization: $0.organization,
                             email: $0.emails.first?.value ?? "", phone: $0.phones.first?.value ?? "")
            }
            fromBook = (book.count, list)
            return list
        }
        guard await ContactBook.access() else { contacts = []; return [] }
        let list = await Task.detached { ContactEntry.loadAll() }.value
        contacts = list
        // Na tien minuten opnieuw inlezen (nieuwe contacten).
        Task { try? await Task.sleep(for: .seconds(600)); self.contacts = nil }
        return list
    }
}

struct ContactEntry: Sendable {
    let id: String
    let name: String
    let organization: String
    let email: String
    let phone: String

    nonisolated static func loadAll() -> [ContactEntry] {
        let keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactOrganizationNameKey,
                    CNContactEmailAddressesKey, CNContactPhoneNumbersKey].map { $0 as CNKeyDescriptor }
        var list: [ContactEntry] = []
        try? CNContactStore().enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { contact, _ in
            let name = [contact.givenName, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ")
            list.append(ContactEntry(id: contact.identifier, name: name.isEmpty ? contact.organizationName : name,
                                     organization: name.isEmpty ? "" : contact.organizationName,
                                     email: (contact.emailAddresses.first?.value as String?) ?? "",
                                     phone: contact.phoneNumbers.first?.value.stringValue ?? ""))
        }
        return list.filter { !$0.name.isEmpty }
    }
}

/// Testmodus: verzonnen contacten en mail om het zoeken te bekijken (de Mac-testmodus heeft geen Gmail).
enum TestSearchData {
    static let contacts: [ContactEntry] = [
        ContactEntry(id: "c1", name: "Esmee de Wit", organization: "Studio Licht", email: "esmee@voorbeeld.nl", phone: ""),
        ContactEntry(id: "c2", name: "Esmee Bakker", organization: "Helpdesk Noord", email: "e.bakker@voorbeeld.nl", phone: ""),
        ContactEntry(id: "c3", name: "Jan Vos", organization: "Bakkerij Zon", email: "jan@voorbeeld.nl", phone: "06 12 34 56 78"),
        ContactEntry(id: "c4", name: "Robin Smit", organization: "", email: "robin@voorbeeld.nl", phone: ""),
    ]

    static let mail: [GmailMailItem] = [
        item("m1", "Esmee de Wit", "Re: planning migratie", "Dinsdag lukt, dan zet ik de laptops klaar voor de overstap.", -1),
        item("m2", "Esmee de Wit", "Offerte werkplekken", "In de bijlage de getekende offerte.", -4),
        item("m3", "Esmee Bakker", "Wachtwoord vergeten", "Ik kom niet meer in mijn mail sinds gisteren.", -9),
        item("m4", "Jan Vos", "Kassa Bakkerij Zon", "De nieuwe kassa staat klaar, wanneer kun je langskomen?", -2),
    ]

    private static func item(_ id: String, _ from: String, _ subject: String, _ snippet: String, _ days: Double) -> GmailMailItem {
        GmailMailItem(id: id, threadID: id, fromName: from, fromAddress: nil, recipients: [], subject: subject,
                      snippet: snippet, date: Date().addingTimeInterval(days * 86400), labels: ["INBOX"],
                      mimeType: "text/plain", listUnsubscribe: false)
    }
}
