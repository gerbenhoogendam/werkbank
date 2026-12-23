import SwiftData
import SwiftUI
import WerkbankCore

/// Wat er gevonden kan worden, in de volgorde van de chips.
enum PhSearchKind: String, CaseIterable, Identifiable {
    case contact, task, subtask, mail, time, event, timeline

    var id: String { rawValue }

    var title: String {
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

    /// Glas: een inktlijn in een glazen rondje, zonder kleur per soort.
    var glyph: GlassIcon {
        switch self {
        case .contact: .person
        case .task: .taskCheck
        case .subtask: .checklist
        case .mail: .mail
        case .time: .clock
        case .event: .calendarBlank
        case .timeline: .timeline
        }
    }
}

enum PhSearchAction {
    case card(UUID)
    case timeEntry(UUID)
    case event(AgendaEvent)
    case mail(PhoneMail)
    case contact(String)
    case timeline(Date)
}

struct PhSearchHit: Identifiable {
    let id: String
    let kind: PhSearchKind
    let title: String
    let detail: String
    var trailing: String?
    let score: Int
    let action: PhSearchAction
}

/// Zoeken over alles op de iPhone, zoals op de Mac: fuzzy over contacten, taken, subtaken, tijd, afspraken en de
/// tijdlijn (lokaal), mail via Gmail in de gekozen mailboxen. "-woord" en een spatie: zonder dat woord (een chip).
/// "aan:" en "cc:" werken in mail; een collega op het domein van je eigen mailboxen is een suggestie.
@MainActor
@Observable
final class PhoneSearchStore {
    enum MailDirection: CaseIterable { case all, from, to }

    var text = "" { didSet { if text != oldValue { schedule() } } }
    var filter: PhSearchKind?
    var excluded: [String] = [] { didSet { if excluded != oldValue { schedule() } } }
    var mailDirection: MailDirection = .all { didSet { if mailDirection != oldValue { schedule() } } }
    var mailboxesOff: Set<String> = [] { didSet { if mailboxesOff != oldValue { schedule() } } }

    private(set) var localHits: [PhSearchHit] = []
    private(set) var mailHits: [PhSearchHit] = []
    private(set) var mailLoading = false
    /// Gmail heeft nog een bladzijde (onderaan de mail zoekt het verder).
    var mailHasMore: Bool { mailNext != nil }

    @ObservationIgnored var context: ModelContext?
    @ObservationIgnored private var localTask: Task<Void, Never>?
    @ObservationIgnored private var mailTask: Task<Void, Never>?
    @ObservationIgnored private var moreTask: Task<Void, Never>?
    @ObservationIgnored private var mailNext: (query: String, q: String, pages: [String: String])?
    @ObservationIgnored private var colleagueList: (key: Int, list: [String])?

    private let gmail = PhoneGmail.shared

    var mailboxes: [String] { gmail.accounts.filter { !mailboxesOff.contains($0) } }

    private static func tokens(_ text: String) -> [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }
    private static func isExclusion(_ token: String) -> Bool { token.count > 1 && token.hasPrefix("-") }

    /// De zoektekst zonder de woorden met een min.
    var query: String { Self.tokens(text).filter { !Self.isExclusion($0) }.joined(separator: " ") }
    var exclusions: [String] { excluded + Self.tokens(text).filter(Self.isExclusion).map { String($0.dropFirst()) } }
    var isSearching: Bool { !query.isEmpty }

    /// "-woord" en een spatie: het woord wordt een chip in het veld. Na de toets (`onChange`), anders toont het veld
    /// de oude tekst nog.
    func acceptExclusion() {
        guard text.hasSuffix(" ") else { return }
        let tokens = Self.tokens(text)
        guard let last = tokens.last, Self.isExclusion(last) else { return }
        let word = String(last.dropFirst())
        if !excluded.contains(where: { $0.caseInsensitiveCompare(word) == .orderedSame }) { excluded.append(word) }
        text = tokens.dropLast().map { $0 + " " }.joined()
    }

    func count(_ kind: PhSearchKind) -> Int { (localHits + mailHits).filter { $0.kind == kind }.count }

    /// Alles op volgorde van treffer.
    var hits: [PhSearchHit] { (localHits + mailHits).sorted { $0.score > $1.score } }

    // MARK: Collega's

    /// Een bekend adres op het domein van je eigen mailboxen dat zo begint ("pv" → pv@ je domein), uit je mailboxen en
    /// het adresboek. Geen vaste lijst: niets in de code.
    var colleagueSuggestions: [String] {
        guard !Klantversie.aan, query.count >= 2, !query.contains(" "), !query.contains("@"), !query.contains(":")
        else { return [] }
        let typed = query.lowercased()
        return colleagueAddresses().filter { $0.hasPrefix(typed) }
            .sorted { ($0.hasPrefix(typed + "@") ? 0 : 1, $0) < ($1.hasPrefix(typed + "@") ? 0 : 1, $1) }
            .prefix(3).map { $0 }
    }

    private func colleagueAddresses() -> [String] {
        let candidates = PhoneAddressBook.shared.candidates()
        let key = candidates.count + gmail.accounts.count * 1_000_000
        if let colleagueList, colleagueList.key == key { return colleagueList.list }
        let accounts = gmail.accounts.map { $0.lowercased() }
        let personal: Set<String> = ["gmail.com", "googlemail.com", "icloud.com", "me.com", "outlook.com", "hotmail.com", "live.nl"]
        let domains = Set(accounts.compactMap { $0.split(separator: "@").last.map(String.init) }).subtracting(personal)
        let all = Set(accounts + candidates.map(\.address))
        let list = domains.isEmpty ? [] : all.filter { address in domains.contains { address.hasSuffix("@" + $0) } }.map { $0 }
        colleagueList = (key, list)
        return list
    }

    // MARK: Zoeken

    /// Alles behalve de mail; ook als de agenda verandert (een afspraak afgevinkt, gewijzigd of weggegooid).
    func scheduleLocal() {
        localTask?.cancel()
        let q = query, without = exclusions
        guard !q.isEmpty else {
            localHits = []
            return
        }
        localTask = Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let found = await searchLocal(q, without: without)
            guard !Task.isCancelled else { return }
            localHits = found
        }
    }

    func schedule() {
        scheduleLocal()
        mailTask?.cancel()
        moreTask?.cancel()
        moreTask = nil
        mailNext = nil
        let q = query, without = exclusions, direction = mailDirection, boxes = mailboxes
        guard !q.isEmpty else {
            mailHits = []
            mailLoading = false
            return
        }
        mailLoading = true
        mailTask = Task {
            try? await Task.sleep(for: .milliseconds(TestMode.isOn ? 150 : 450))
            guard !Task.isCancelled else { return }
            var form = MailSearchForm()
            switch direction {
            case .all: form.words = q
            case .from: form.from = q
            case .to: form.to = q
            }
            // Gmail kent "-woord" zelf.
            form.words = ([form.words] + without.map { "-" + $0 }).filter { !$0.isEmpty }.joined(separator: " ")
            let query = form.query()
            var page: (results: [(account: String, item: GmailMailItem)], next: [String: String]) = ([], [:])
            if !boxes.isEmpty { page = await gmail.searchPage(query, from: boxes.map { ($0, nil) }) }
            guard !Task.isCancelled else { return }
            mailHits = Self.mailHits(page.results, q: q, offset: 0)
            mailNext = page.next.isEmpty ? nil : (query, q, page.next)
            mailLoading = false
        }
    }

    /// De volgende bladzijde van Gmail achter de mail die er staat.
    func loadMoreMail() {
        guard moreTask == nil, let next = mailNext else { return }
        moreTask = Task {
            let page = await gmail.searchPage(next.query, from: next.pages.map { ($0.key, $0.value) })
            guard !Task.isCancelled else { return }
            let known = Set(mailHits.map(\.id))
            let more = Self.mailHits(page.results, q: next.q, offset: mailHits.count).filter { !known.contains($0.id) }
            mailHits += more
            mailNext = page.next.isEmpty || more.isEmpty ? nil : (next.query, next.q, page.next)
            moreTask = nil
        }
    }

    private static func mailHits(_ results: [(account: String, item: GmailMailItem)], q: String, offset: Int) -> [PhSearchHit] {
        let gmail = PhoneGmail.shared
        let multiple = gmail.accounts.count > 1
        return results.enumerated().map { index, result in
            let item = result.item
            let score = FuzzyMatch.best(q, title: item.fromName ?? "", other: [item.subject, item.snippet]) ?? 0
            let date = item.date?.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "nl_NL"))) ?? ""
            let box = multiple ? gmail.displayName(result.account) : ""
            return PhSearchHit(id: "mail-\(result.account)-\(item.threadID)", kind: .mail,
                               title: item.subject.isEmpty ? "(geen onderwerp)" : item.subject,
                               detail: [item.senderDisplay, item.snippet].filter { !$0.isEmpty }.joined(separator: " · "),
                               trailing: [date, box].filter { !$0.isEmpty }.joined(separator: " · "),
                               score: score - 50 - (offset + index) * 5,
                               action: .mail(PhoneMail(item: item, account: result.account)))
        }
    }

    private func searchLocal(_ q: String, without: [String]) async -> [PhSearchHit] {
        var hits: [PhSearchHit] = []
        func kept(_ texts: String?...) -> Bool {
            without.isEmpty || !texts.contains { text in without.contains { text?.localizedStandardContains($0) == true } }
        }
        let nl = Locale(identifier: "nl_NL")
        if let context {
            let cards = (try? context.fetch(FetchDescriptor<TodoCard>())) ?? []
            let titles = Dictionary(cards.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
            for card in cards where kept(card.title, card.clientLabel, card.notes, card.senderLine) {
                guard let score = FuzzyMatch.best(q, title: card.title,
                                                  other: [card.clientLabel ?? "", card.notes, card.senderLine ?? ""]) else { continue }
                let place = card.completedAt != nil ? "Afgerond" : card.column.title
                let detail = [place, card.clientLabel].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                hits.append(PhSearchHit(id: "card-\(card.id)", kind: .task, title: card.title, detail: detail,
                                        score: score - (card.completedAt != nil ? 300 : 0), action: .card(card.id)))
            }
            for subtask in (try? context.fetch(FetchDescriptor<Subtask>())) ?? [] {
                guard kept(subtask.title), let score = FuzzyMatch.score(q, in: subtask.title),
                      let parent = titles[subtask.cardID] else { continue }
                hits.append(PhSearchHit(id: "sub-\(subtask.id)", kind: .subtask, title: subtask.title, detail: "in \(parent)",
                                        score: score - (subtask.isDone ? 200 : 0), action: .card(subtask.cardID)))
            }
            let entries = Klantversie.aan ? [] : (try? context.fetch(FetchDescriptor<TimeEntry>())) ?? []
            for entry in entries where kept(entry.title, entry.client, entry.workDescription) {
                guard let score = FuzzyMatch.best(q, title: entry.title, other: [entry.client, entry.workDescription]) else { continue }
                let date = (entry.firstStart ?? entry.createdAt).formatted(.dateTime.day().month(.abbreviated).locale(nl))
                hits.append(PhSearchHit(id: "time-\(entry.id)", kind: .time, title: entry.title,
                                        detail: [entry.client, date].filter { !$0.isEmpty }.joined(separator: " · "),
                                        trailing: "\(Billing.formatHours(TimerService.billedHours(entry))) u",
                                        score: score - (entry.isWritten ? 150 : 0), action: .timeEntry(entry.id)))
            }
        }
        // Afspraken: twee jaar terug en een half jaar vooruit, nieuwste bovenaan, in de gemengde lijst onder de beste
        // andere treffers.
        let today = Calendar.current.startOfDay(for: .now)
        let from = today.addingTimeInterval(-730 * 86400), to = today.addingTimeInterval(180 * 86400)
        // De eerste keer duurt de agenda even: wat er al is, komt alvast in beeld.
        if !Task.isCancelled, !CalendarService.shared.isReady(from: from, to: to, hiddenCalendarIDs: []) { localHits = hits }
        let events = await CalendarService.shared.eventsInBackground(from: from, to: to, hiddenCalendarIDs: [])
        var found: [(event: AgendaEvent, score: Int)] = []
        for event in events where kept(event.title, event.location) {
            guard let score = FuzzyMatch.best(q, title: event.title, other: [event.location ?? ""]) else { continue }
            found.append((event, score))
        }
        let best = max(found.map(\.score).max() ?? 0, hits.map(\.score).max() ?? 0)
        for (index, item) in found.sorted(by: { $0.event.start > $1.event.start }).enumerated() {
            let event = item.event
            let when = event.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year().locale(nl))
            let time = event.isAllDay ? "hele dag" : DutchDate.range(event.start, event.end)
            hits.append(PhSearchHit(id: "event-\(event.id)", kind: .event, title: event.title, detail: "\(when) · \(time)",
                                    score: best - 250 - index, action: .event(event)))
        }
        // De tijdlijn van de Mac (via iCloud), onder de rest. Hetzelfde venster op meer dagen één keer: de laatste dag.
        if !Klantversie.aan {
            let words = ([q] + without.map { "-" + $0 }).joined(separator: " ")
            let days = await PhoneTimeline.shared.allDays()
            let timeline = await Task.detached(priority: .userInitiated) { Timeline.search(words, days: days) }.value
            var seen: [String: Int] = [:]
            var newest: [TimelineSearchHit] = []
            for hit in timeline {
                let key = hit.kind == .clip ? hit.id : "\(hit.kind)|\(hit.app)|\(hit.title)"
                if seen[key] == nil { newest.append(hit) }
                seen[key, default: 0] += 1
            }
            for hit in newest.prefix(60) {
                let title = hit.title.isEmpty ? hit.app : hit.title
                let key = hit.kind == .clip ? hit.id : "\(hit.kind)|\(hit.app)|\(hit.title)"
                let more = (seen[key] ?? 1) > 1 ? "\(seen[key] ?? 1) dagen" : ""
                let daysAgo = Int(today.timeIntervalSince(hit.day) / 86400)
                let when = hit.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(nl))
                    + " · " + DutchDate.time(hit.start)
                let what: String = switch hit.kind {
                case .window: hit.title.isEmpty ? "" : hit.app
                case .teamViewer: "TeamViewer"
                case .call: hit.app == "Bellen" ? "Gesprek" : "Gesprek · " + hit.app
                case .clip: "Gekopieerd"
                }
                let minutes = Int(hit.total / 60)
                hits.append(PhSearchHit(id: "timeline-\(hit.id)", kind: .timeline, title: title,
                                        detail: [when, what, more].filter { !$0.isEmpty }.joined(separator: " · "),
                                        trailing: minutes >= 1 ? (minutes < 60 ? "\(minutes) min" : "\(minutes / 60) u \(minutes % 60) min") : nil,
                                        score: (FuzzyMatch.best(q, title: title, other: [hit.app]) ?? 0) - 300 - daysAgo * 5,
                                        action: .timeline(hit.start)))
            }
        }
        let contacts = PhoneContacts.shared
        if contacts.people.isEmpty { await contacts.load() }
        for person in contacts.people {
            let card = person.shown
            let email = card.emails.first?.value ?? ""
            guard kept(person.name, card.organization, email),
                  let score = FuzzyMatch.best(q, title: person.name, other: [card.organization] + card.emails.map(\.value))
            else { continue }
            let detail = [card.organization, email.isEmpty ? (card.phones.first?.value ?? "") : email]
                .filter { !$0.isEmpty }.joined(separator: " · ")
            hits.append(PhSearchHit(id: "contact-\(person.id)", kind: .contact, title: person.name, detail: detail,
                                    score: score + 20, action: .contact(person.id)))
        }
        // Per soort hooguit 30, behalve afspraken (die staan op datum).
        var perKind: [PhSearchKind: Int] = [:]
        return hits.sorted { $0.score > $1.score }.filter { hit in
            perKind[hit.kind, default: 0] += 1
            return hit.kind == .event || perKind[hit.kind]! <= 30
        }
    }
}

/// Het zoekscherm (de loep naast de tabbalk). Glas: de treffers per soort in witte kaarten; onderin, bij de duim, de
/// soorten, een collega als suggestie en het veld met het kruisje ernaast.
struct PhoneGlobalSearch: View {
    @Environment(\.modelContext) private var context
    @Environment(\.phClose) private var phClose
    @Environment(\.dismiss) private var dismiss
    @Environment(\.phInCover) private var inCover
    @State private var store = PhoneSearchStore()
    @FocusState private var focused: Bool

    @State private var openCard: TodoCard?
    @State private var openEntry: TimeEntry?
    @State private var openEvent: AgendaEvent?
    @State private var openMail: PhoneMail?
    @State private var openPerson: PhoneContacts.Person?
    @State private var writeTimeAfterEvent = false

    private let gmail = PhoneGmail.shared

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                results
                    .padding(.horizontal, PhSize.pad)
                    .padding(.top, 16)
                    .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            bottom
        }
        .phScreen()
        .onAppear {
            store.context = context
            focused = true
        }
        .onChange(of: CalendarService.shared.revision) { store.scheduleLocal() }
        .phPanel(item: $openCard) { card in
            PhoneTaskDetailView(card: card)
                .phDetents([.medium, .large])
                .presentationBackground { if Ph.isGlas { Color.clear } else { PhPaper() } }
        }
        .phPanel(item: $openEntry) { entry in
            TijdEntryEditor(entry: entry) {
                openEntry = nil
                TimerService.discard(entry, in: context)
                AppState.shared.showToast("Tijdregel verwijderd")
            }
        }
        .phPanel(item: $openPerson) { person in
            ContactDetail(person: person)
        }
        .sheet(item: $openMail) { mail in
            PhoneThreadView(mail: mail, inSheet: true)
                .presentationBackground { PhPaper() }
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $openEvent, onDismiss: {
            guard writeTimeAfterEvent else { return }
            writeTimeAfterEvent = false
            close()
            AppState.shared.timeEntry = .choose
        }) { event in
            AgendaEventSheet(event: event) {
                writeTimeAfterEvent = true
                openEvent = nil
            }
        }
    }

    private func close() { if let phClose { phClose() } else { dismiss() } }

    // MARK: Treffers

    /// Soorten op volgorde van hun beste treffer; met een gekozen soort alleen die, helemaal.
    private var sections: [(kind: PhSearchKind, hits: [PhSearchHit])] {
        let all = store.hits
        if let filter = store.filter {
            let hits = all.filter { $0.kind == filter }
            return hits.isEmpty ? [] : [(filter, hits)]
        }
        var order: [PhSearchKind] = []
        var byKind: [PhSearchKind: [PhSearchHit]] = [:]
        for hit in all {
            if byKind[hit.kind] == nil { order.append(hit.kind) }
            byKind[hit.kind, default: []].append(hit)
        }
        return order.map { ($0, byKind[$0] ?? []) }
    }

    @ViewBuilder
    private var results: some View {
        let sections = self.sections
        LazyVStack(spacing: 12) {
            ForEach(sections, id: \.kind) { section in
                let limited = store.filter == nil && section.hits.count > 3
                VStack(spacing: 0) {
                    Button { if limited { store.filter = section.kind } } label: {
                        HStack(spacing: 9) {
                            kindIcon(section.kind)
                            Text(section.kind.title).font(Ph.text(PhSize.title, .semibold)).foregroundStyle(Ph.ink)
                            Text(countText(section.kind)).font(Ph.text(PhSize.caption)).monospacedDigit().foregroundStyle(Ph.ink2)
                            Spacer()
                            if limited { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ph.ink3) }
                        }
                        .padding(.leading, 12)
                        .padding(.trailing, PhSize.pad)
                        .padding(.top, 12)
                        .padding(.bottom, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .allowsHitTesting(limited)
                    ForEach(limited ? Array(section.hits.prefix(3)) : section.hits) { hit in
                        row(hit)
                    }
                    if store.filter == .mail, store.mailHasMore {
                        ProgressView().tint(Ph.ink2).padding(.vertical, 10)
                            .onAppear { store.loadMoreMail() }
                    }
                }
                .padding(.bottom, 4)
                .phCard(radius: 24)
                .clipShape(PhRect(radius: 24))
            }
            if store.isSearching, sections.isEmpty, !store.mailLoading {
                Text("Niets gevonden").font(Ph.text(PhSize.body)).foregroundStyle(Ph.ink2).padding(.top, 40)
            }
            if store.mailLoading { ProgressView().tint(Ph.ink2).padding(.top, 8) }
        }
    }

    private func countText(_ kind: PhSearchKind) -> String {
        let count = store.count(kind)
        return kind == .mail && store.mailHasMore ? "\(count)+" : "\(count)"
    }

    private func kindIcon(_ kind: PhSearchKind) -> some View {
        GlassIconView(icon: kind.glyph, size: 17, weight: 1.7)
            .foregroundStyle(Ph.ink)
            .frame(width: 30, height: 30)
            .background(PhGlass())
            .accessibilityHidden(true)
    }

    private func row(_ hit: PhSearchHit) -> some View {
        Button { open(hit) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(hit.title).font(Ph.text(PhSize.body, .semibold)).foregroundStyle(Ph.ink).lineLimit(1)
                    if !hit.detail.isEmpty {
                        Text(hit.detail).font(Ph.text(PhSize.caption)).foregroundStyle(Ph.ink2).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if let trailing = hit.trailing, !trailing.isEmpty {
                    Text(trailing).font(Ph.text(12.5)).monospacedDigit().foregroundStyle(Ph.ink2).lineLimit(1)
                }
            }
            .padding(.horizontal, PhSize.pad)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(Ph.hair).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func open(_ hit: PhSearchHit) {
        switch hit.action {
        case .card(let id):
            openCard = try? context.fetch(FetchDescriptor<TodoCard>(predicate: #Predicate { $0.id == id })).first
        case .timeEntry(let id):
            openEntry = try? context.fetch(FetchDescriptor<TimeEntry>(predicate: #Predicate { $0.id == id })).first
        case .event(let event):
            openEvent = event
        case .mail(let mail):
            openMail = mail
        case .contact(let id):
            openPerson = PhoneContacts.shared.person(id)
        case .timeline(let time):
            let navigation = PhoneNavigation.shared
            navigation.timelineDay = time
            if navigation.tab != .tijdlijn {
                PhFold.foldAway(above: PhFold.tabBarTop)
                navigation.tab = .tijdlijn
            }
            close()
        }
    }

    // MARK: Onderin

    private var bottom: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.filter == .mail {
                mailChips
            }
            if store.isSearching { kindChips }
            let colleagues = store.colleagueSuggestions
            if !colleagues.isEmpty {
                HStack(spacing: 6) {
                    ForEach(colleagues, id: \.self) { address in
                        Button { store.text = address } label: {
                            Label(address, systemImage: "person.crop.circle")
                                .font(Ph.text(PhSize.label, .semibold))
                                .foregroundStyle(Ph.ink)
                                .lineLimit(1)
                                .padding(.horizontal, 14)
                                .frame(height: 36)
                                .background(Capsule().fill(Ph.lime.opacity(0.14)))
                                .overlay(Capsule().strokeBorder(Ph.lime.opacity(0.55), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Collega \(address)")
                    }
                }
                .padding(.horizontal, PhSize.pad)
            }
            HStack(spacing: 8) {
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)) }
                    .buttonStyle(PhIconButtonStyle(size: 52))
                    .accessibilityLabel("Sluiten")
                field
            }
            .padding(.horizontal, PhSize.pad)
        }
        .padding(.top, 10)
        .padding(.bottom, inCover ? 22 : 8)
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .semibold)).foregroundStyle(Ph.ink2)
            if store.filter == .mail {
                chipInField(icon: .mail, text: nil, tint: Ph.ink, label: "Alleen mail weghalen") {
                    store.filter = nil
                }
            }
            ForEach(store.excluded, id: \.self) { word in
                chipInField(icon: nil, text: word, tint: Ph.danger, label: "Zonder \(word) weghalen") {
                    store.excluded.removeAll { $0 == word }
                }
            }
            TextField("", text: $store.text)
                .font(Ph.text(17, .medium))
                .foregroundStyle(Ph.ink)
                .tint(Ph.lime)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($focused)
                .onChange(of: store.text) { store.acceptExclusion() }
                .accessibilityLabel("Zoeken")
            if !store.text.isEmpty || !store.excluded.isEmpty {
                Button {
                    store.text = ""
                    store.excluded = []
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(Ph.ink3)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Alles wissen")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .frame(height: 52)
        .background(PhGlass())
        .contentShape(Capsule())
        .onTapGesture { focused = true }
    }

    private func chipInField(icon: GlassIcon?, text: String?, tint: Color, label: String, remove: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            if let icon { GlassIconView(icon: icon, size: 15, weight: 1.8) }
            if let text { Text("zonder ").font(Ph.text(13.5)) + Text(text).font(Ph.text(13.5, .semibold)) }
            Button(action: remove) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
        }
        .foregroundStyle(tint)
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(height: 30)
        .background(Capsule().fill(tint.opacity(0.13)))
        .fixedSize()
    }

    /// Alles en per soort, met hoeveel er gevonden is; een soort zonder treffers staat er niet.
    private var kindChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                PhChip(title: "Alles \(store.hits.count)", isOn: store.filter == nil, plain: true) { store.filter = nil }
                ForEach(PhSearchKind.allCases) { kind in
                    let count = store.count(kind)
                    // Mail staat er altijd (met mailboxen): ook zonder treffers wil je Van/Naar en de mailboxen kunnen kiezen.
                    if count > 0 || (kind == .mail && !gmail.accounts.isEmpty) {
                        PhChip(title: "\(kind.title) \(countText(kind))", isOn: store.filter == kind, plain: true) {
                            store.filter = store.filter == kind ? nil : kind
                        }
                    }
                }
            }
            .padding(.horizontal, PhSize.pad)
        }
        .scrollIndicators(.never)
    }

    /// Mail gekozen: alles, van of naar, en welke mailboxen (standaard alle; de laatste blijft aan).
    private var mailChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            if gmail.accounts.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(gmail.accounts, id: \.self) { account in
                            let on = !store.mailboxesOff.contains(account)
                            Button {
                                if on {
                                    guard store.mailboxes.count > 1 else { return }
                                    store.mailboxesOff.insert(account)
                                } else {
                                    store.mailboxesOff.remove(account)
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 15, weight: .semibold))
                                    Text(gmail.displayName(account)).font(Ph.text(PhSize.label, .semibold))
                                }
                                .foregroundStyle(on ? Ph.lime : Ph.ink2)
                                .padding(.leading, 10)
                                .padding(.trailing, 13)
                                .frame(height: 36)
                                .background { if on { Capsule().fill(Ph.lime.opacity(0.14)) } else { PhGlass(lifted: false) } }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(gmail.displayName(account))
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, PhSize.pad)
                }
                .scrollIndicators(.never)
            }
            HStack(spacing: 6) {
                ForEach([(PhoneSearchStore.MailDirection.all, "Alles"), (.from, "Van"), (.to, "Naar")], id: \.1) { item in
                    PhChip(title: item.1, isOn: store.mailDirection == item.0, plain: true) { store.mailDirection = item.0 }
                }
            }
            .padding(.horizontal, PhSize.pad)
        }
    }
}
