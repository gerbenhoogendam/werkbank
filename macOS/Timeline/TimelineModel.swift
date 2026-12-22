import SwiftData
import SwiftUI
import WerkbankCore

/// Een blok op een baan van de tijdlijn.
struct TimelineBlock {
    var start: Date
    var end: Date
    var label: String
    var client: String?
    var via = ""
    var input: [ClosedRange<Date>] = []
    var away = false
    var app = ""
    var title = ""
    /// Bij een tijdregel: wat er gedaan is.
    var detail = ""
    /// Bij een venster: de app, voor zijn icoon.
    var bundleID = ""
    /// De kleur op de baan: bij een venster die van de app, anders die van de klant.
    var tint = TimelineTint.none

    func contains(_ time: Date) -> Bool { start <= time && time < end }
    var inputDuration: TimeInterval { input.reduce(0) { $0 + $1.upperBound.timeIntervalSince($1.lowerBound) } }
}

/// Een app van de dag, met hoe lang hij vooraan stond (voor de rijen onder Appgebruik).
struct TimelineAppUsage: Equatable {
    let name: String
    let bundleID: String
    let total: TimeInterval
}

/// Een sessie van langer dan tien minuten: een kaart bovenaan.
struct TimelineCard: Identifiable, Equatable {
    let id: Int
    let kind: String
    let icon: String
    let name: String
    let start: Date
    let end: Date
    let input: TimeInterval?
    let client: String?
    let via: String
    /// Uren van tijdregels die met de sessie overlappen; nil als er geen zijn.
    let written: Double?
}

/// Alles wat de tijdlijn van één dag toont, één keer berekend (niet bij elke beweging van de muis).
struct TimelineModel {
    var from: Date
    var to: Date
    var windows: [TimelineBlock] = []
    /// Apps van de dag, de meest gebruikte eerst, en per app zijn vensters (bij een browser: de tabbladen).
    var apps: [TimelineAppUsage] = []
    var appBlocks: [String: [TimelineBlock]] = [:]
    var teamViewer: [TimelineBlock] = []
    var calls: [TimelineBlock] = []
    var agenda: [TimelineBlock] = []
    var written: [TimelineBlock] = []
    var clips: [TimelineClip] = []
    /// De kleur van elk gekopieerd stuk: die van de app waarin gekopieerd werd.
    var clipTints: [TimelineTint] = []
    var cards: [TimelineCard] = []
    var onMac: TimeInterval = 0
    var input: TimeInterval = 0
    var writtenHours: Double = 0
    /// Werk voor een klant dat nog niet in Tijd schrijven staat (stap 2: Voorgesteld, Alles schrijven, Tijd schrijven).
    var proposals: [TimelineProposal] = []
    var proposedHours: Double { proposals.reduce(0) { $0 + Self.hours($1) } }
    /// Telt op bij elke nieuwe berekening (de banen tekenen alleen dan opnieuw).
    var revision = 0

    static let minimumSession: TimeInterval = 600
    /// De werkdag van de tijdlijn, in uren. De dag loopt over alles wat er vastligt, en minstens over de werkdag.
    static let workHours = 8...18

    /// De werkdag van de dag in beeld.
    var workday: ClosedRange<Date> {
        let start = Calendar.current.startOfDay(for: from.addingTimeInterval(to.timeIntervalSince(from) / 2))
        let hours = Self.workHours
        return start.addingTimeInterval(Double(hours.lowerBound) * 3600)...start.addingTimeInterval(Double(hours.upperBound) * 3600)
    }

    /// Uren van een voorstel, afgerond zoals Tijd schrijven afrondt.
    static func hours(_ proposal: TimelineProposal) -> Double {
        Billing.billedHours(seconds: proposal.seconds, unitMinutes: AppSettings.roundingMinutes)
    }

    /// Apps die je bij de apps niet wilt zien (rechtsklik op een app, of Voorkeuren › Weergave).
    static func hiddenApps(_ raw: String?) -> [String] { (raw ?? "").split(separator: "\n").map(String.init) }

    @MainActor
    static func build(day: TimelineDay, date: Date, context: ModelContext, revision: Int) -> TimelineModel {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
        let defaults = UserDefaults.standard
        let tints = TimelineAppTints.shared

        let clients = TimelineClientCache.current()
        func guess(_ text: String, loose: Bool = false, via: String = "venstertitel") -> TimelineGuess? {
            let key = "\(loose)|\(via)|\(text)"
            if let known = TimelineClientCache.guesses[key] { return known }
            let found = clients.guess(text, looseNames: loose, nameVia: via)
            TimelineClientCache.guesses[key] = found
            return found
        }

        let isTeamViewer: (TimelineSpan) -> Bool = { $0.app == "TeamViewer" || $0.bundleID.hasPrefix("com.teamviewer") }
        // Vensters, met de tijd weg van de Mac als eigen blok. Een TeamViewer-venster raadt zoals de TeamViewer-baan.
        var windows: [TimelineBlock] = []
        var previousEnd: Date?
        for span in day.windows.sorted(by: { $0.start < $1.start }) {
            if let previousEnd, span.start.timeIntervalSince(previousEnd) >= TimelineStore.awayAfter {
                windows.append(TimelineBlock(start: previousEnd, end: span.start, label: "Weg van de Mac", away: true,
                                             app: "Weg van de Mac"))
            }
            let found = span.title.isEmpty ? nil
                : isTeamViewer(span) ? guess(span.title, loose: true, via: "TeamViewer-naam") : guess(span.title)
            windows.append(TimelineBlock(start: span.start, end: span.end,
                                         label: span.title.isEmpty ? span.app : span.app + " · " + span.title,
                                         client: found?.client, via: found?.via ?? "", input: span.input,
                                         app: span.app, title: span.title, bundleID: span.bundleID,
                                         tint: tints.tint(span.bundleID)))
            previousEnd = max(previousEnd ?? span.end, span.end)
        }
        let teamViewer = day.teamViewer.map { span in
            let found = guess(span.title, loose: true, via: "TeamViewer-naam")
            return TimelineBlock(start: span.start, end: span.end, label: span.title, client: found?.client,
                                 via: found?.via ?? "", app: "TeamViewer", title: span.title, tint: .client(found?.client))
        }
        let calls = (day.calls.map { span -> TimelineBlock in
            let isNumber = span.title.filter(\.isNumber).count >= 9
            let found = span.title.isEmpty ? nil : isNumber ? clients.guess(number: span.title) : guess(span.title, via: "naam")
            // Zonder toegang tot toegankelijkheid is alleen bekend dat er gebeld werd.
            let name = span.title.isEmpty ? "Gesprek" : span.title
            return TimelineBlock(start: span.start, end: span.end, label: name, client: found?.client,
                                 via: found?.via ?? "", app: "Bellen", title: name, tint: .client(found?.client))
        } + PhoneCallHistory.shared.calls(from: start, to: end).map { call in
            // Van de iPhone (via iCloud): de naam uit zijn contacten, anders uit het adresboek, anders het nummer.
            let name = call.name ?? clients.person(number: call.number) ?? call.number
            let found = clients.guess(number: call.number) ?? (call.name.flatMap { guess($0, via: "naam") })
            return TimelineBlock(start: call.start, end: call.end, label: name, client: found?.client,
                                 via: found?.via ?? "", app: call.service, title: name, tint: .client(found?.client))
        }).sorted { $0.start < $1.start }

        // Agenda en Tijd schrijven van die dag.
        let hidden = AppSettings.parseHidden(defaults.string(forKey: SettingsKey.hiddenCalendars))
            .union(AppSettings.parseHidden(defaults.string(forKey: SettingsKey.agendaHidden)))
        let agenda = CalendarService.shared.events(from: start, to: end, hiddenCalendarIDs: hidden)
            .filter { !$0.isAllDay }
            .map { event in
                let client = guess(event.title)?.client
                return TimelineBlock(start: event.start, end: event.end, label: event.title, client: client,
                                     app: event.calendarTitle, title: event.title, tint: .client(client))
            }
        let descriptor = FetchDescriptor<TimeEntry>(predicate: #Predicate {
            ($0.firstStart ?? $0.createdAt) >= start && ($0.firstStart ?? $0.createdAt) < end
        })
        let entries = (try? context.fetch(descriptor)) ?? []
        let written = entries.map { entry in
            let begin = entry.firstStart ?? entry.createdAt
            let finish = entry.status == .running ? Date.now : (entry.finishedAt ?? begin.addingTimeInterval(entry.elapsed()))
            let hours = TimerService.billedHours(entry)
            let client = entry.client.isEmpty ? nil : entry.client
            return TimelineBlock(start: begin, end: max(finish, begin.addingTimeInterval(60)),
                                 label: Billing.formatHours(hours) + " u", client: client, title: entry.title,
                                 detail: entry.workDescription.isEmpty ? entry.title : entry.workDescription,
                                 tint: .client(client))
        }
        let writtenSpans = zip(written, entries.map(TimerService.billedHours)).map { (span: $0.start...$0.end, hours: $1) }

        // Kaarten: vensters, TeamViewer-sessies en gesprekken van minstens tien minuten.
        func writtenHours(_ from: Date, _ to: Date) -> Double? { Timeline.writtenShare(writtenSpans, from: from, to: to) }
        var cards: [(Date, TimelineCard)] = []
        // Voor de voorstellen: sessies en gesprekken met een klant.
        var activities: [TimelineActivity] = calls.compactMap { call in
            call.client.map { TimelineActivity(start: call.start, end: call.end, kind: .call, name: call.title, client: $0) }
        }
        for session in Timeline.sessions(day.windows.filter { !isTeamViewer($0) }, minimum: minimumSession) {
            let found = session.title.isEmpty ? nil : guess(session.title)
            if let client = found?.client {
                activities.append(TimelineActivity(start: session.start, end: session.end, kind: .window,
                                                   name: session.title, client: client))
            }
            let kind = session.app == "Zwoegbank" && session.title.hasPrefix("Opstellen") ? "Opstellen"
                : Timeline.kind(app: session.app, title: session.title)
            cards.append((session.start, TimelineCard(
                id: cards.count, kind: kind, icon: icon(kind: kind, app: session.app),
                name: session.title.isEmpty ? session.app : session.title, start: session.start, end: session.end,
                input: session.input, client: found?.client, via: found?.via ?? "",
                written: writtenHours(session.start, session.end))))
        }
        for session in Timeline.sessions(day.teamViewer, minimum: minimumSession) {
            let found = guess(session.title, loose: true, via: "TeamViewer-naam")
            if let client = found?.client {
                activities.append(TimelineActivity(start: session.start, end: session.end, kind: .teamViewer,
                                                   name: session.title, client: client))
            }
            let input = day.windows.filter { isTeamViewer($0) && $0.title == session.title && $0.start < session.end && $0.end > session.start }
                .reduce(0) { $0 + $1.inputDuration }
            cards.append((session.start, TimelineCard(
                id: cards.count, kind: "TeamViewer", icon: "arrow.left.arrow.right", name: session.title,
                start: session.start, end: session.end, input: input > 0 ? input : nil, client: found?.client,
                via: found?.via ?? "", written: writtenHours(session.start, session.end))))
        }
        for call in calls where call.end.timeIntervalSince(call.start) >= minimumSession {
            cards.append((call.start, TimelineCard(
                id: cards.count, kind: "Bellen", icon: "phone", name: call.title, start: call.start, end: call.end,
                input: nil, client: call.client, via: call.via, written: writtenHours(call.start, call.end))))
        }

        // Van het begin van de werkdag (of eerder) tot het einde (of later), op hele uren.
        let times = (windows + teamViewer + calls + written).flatMap { [$0.start, $0.end] }
        let first = times.min().map { calendar.component(.hour, from: $0) } ?? workHours.lowerBound
        let last = times.max().map { calendar.component(.hour, from: $0) + 1 } ?? workHours.upperBound
        let fromHour = min(workHours.lowerBound, first), toHour = max(workHours.upperBound, min(24, last), fromHour + 1)

        var model = TimelineModel(from: start.addingTimeInterval(Double(fromHour) * 3600),
                                  to: start.addingTimeInterval(Double(toHour) * 3600))
        // `window(at:)` zoekt in tweeën en rekent op deze volgorde.
        assert(zip(windows, windows.dropFirst()).allSatisfy { $0.start <= $1.start })
        model.windows = windows
        var totals: [String: (bundleID: String, total: TimeInterval)] = [:]
        for span in day.windows where !span.app.isEmpty {
            totals[span.app, default: (span.bundleID, 0)].total += span.duration
        }
        let hiddenApps = Set(hiddenApps(defaults.string(forKey: SettingsKey.timelineHiddenApps)))
        model.apps = totals.filter { !hiddenApps.contains($0.key) }
            .map { TimelineAppUsage(name: $0.key, bundleID: $0.value.bundleID, total: $0.value.total) }
            .sorted { $0.total > $1.total }
        // In de rij van een app staat de titel (het tabblad), niet nog eens de app.
        model.appBlocks = Dictionary(grouping: windows.filter { !$0.away }, by: \.app).mapValues { blocks in
            blocks.map { block in
                var block = block
                block.label = block.title.isEmpty ? block.app : block.title
                return block
            }
        }
        model.teamViewer = teamViewer
        model.calls = calls
        model.agenda = agenda
        model.written = written
        model.clips = day.clips.sorted { $0.time < $1.time }
        model.clipTints = model.clips.map { tints.tint(totals[$0.app]?.bundleID ?? "") }
        model.cards = cards.sorted { $0.0 < $1.0 }.enumerated().map { index, item in
            let card = item.1
            return TimelineCard(id: index, kind: card.kind, icon: card.icon, name: card.name, start: card.start,
                                end: card.end, input: card.input, client: card.client, via: card.via, written: card.written)
        }
        model.onMac = day.windows.reduce(0) { $0 + $1.duration }
        model.input = day.windows.reduce(0) { $0 + $1.inputDuration }
        model.writtenHours = entries.reduce(0) { $0 + TimerService.billedHours($1) }
        model.proposals = Timeline.proposals(activities, booked: written.map { $0.start...$0.end },
                                             skipped: TimelineStore.shared.skipped(on: start))
        model.revision = revision
        return model
    }

    /// Het blok van een aangeklikt onderdeel (nil bij een voorstel of iets gekopieerds).
    func block(_ item: TimelineItem?) -> TimelineBlock? {
        guard case .block(let lane, let index) = item else { return nil }
        let list: [TimelineBlock] = switch lane {
        case .windows: windows
        case .app(let name): appBlocks[name] ?? []
        case .teamViewer: teamViewer
        case .calls: calls
        case .agenda: agenda
        case .written: written
        case .clips, .more: []
        }
        return list.indices.contains(index) ? list[index] : nil
    }

    /// Het begin van een aangeklikt onderdeel: zo is na het opnieuw opbouwen van de dag te zien of het nog hetzelfde is.
    func start(of item: TimelineItem?) -> Date? {
        switch item {
        case .proposal(let index): proposals.indices.contains(index) ? proposals[index].start : nil
        case .clip(let index): clips.indices.contains(index) ? clips[index].time : nil
        default: block(item)?.start
        }
    }

    /// Het venster op een tijdstip (het laatste dat eroverheen loopt). Zoekt in tweeën: bij door de tijd gaan wordt dit
    /// bij elk beeld gevraagd, en een drukke dag heeft meer dan duizend vensters.
    func window(at time: Date) -> TimelineBlock? {
        var low = 0, high = windows.count
        while low < high {
            let middle = (low + high) / 2
            if windows[middle].start <= time { low = middle + 1 } else { high = middle }
        }
        // `low` is het eerste venster dat na het tijdstip begint; een van de paar ervoor loopt eroverheen.
        for index in stride(from: low - 1, through: max(low - 8, 0), by: -1) where windows[index].contains(time) {
            return windows[index]
        }
        return nil
    }

    private static func icon(kind: String, app: String) -> String {
        switch kind {
        case "Microsoft 365", "Google Workspace": "globe"
        case "Opstellen": "square.and.pencil"
        default: ["Mail", "Outlook", "Zwoegbank"].contains(app) ? "envelope" : "macwindow"
        }
    }
}

/// De index voor het raden van klanten: alleen opnieuw opbouwen als de klantenlijst of het adresboek veranderde.
@MainActor
enum TimelineClientCache {
    private static var key = ""
    private static var cached: TimelineClients?
    /// Wat er per tekst geraden is, over de opbouw heen: de tijdlijn van vandaag bouwt elke vijf seconden opnieuw op en
    /// raadde dan elke venstertitel opnieuw. Vervalt met de klanten en het adresboek.
    static var guesses: [String: TimelineGuess?] = [:]

    static func current() -> TimelineClients {
        let directory = ClientDirectory.shared
        let book = AddressBookStore.shared
        let now = "\(directory.records.count)|\(directory.domainMap.count)|\(book.version)|\(book.contacts.count)"
        if let cached, now == key {
            if guesses.count > 5000 { guesses = [:] }
            return cached
        }
        guesses = [:]
        let built = TimelineClients(clients: directory.records, domainMap: directory.domainMap, contacts: book.contacts)
        key = now
        cached = built
        return built
    }
}

/// Kleuren per klant (vast per naam), zoals op het ontwerp; zonder klant grijs.
extension TimelineTint {
    static func client(_ name: String?) -> TimelineTint {
        name.map { clients[Timeline.colorIndex(for: $0, count: clients.count)] } ?? none
    }

    static func colors(_ client: String?) -> (bg: Color, fg: Color) {
        let tint = Self.client(client)
        return (tint.bg, tint.fg)
    }

    /// Voor de uitleg van Open en Invoer onder de banen: het blauw van het ontwerp.
    static var legend: (bg: Color, fg: Color) { (clients[0].bg, clients[0].fg) }
}

/// Tijden en duur zoals in de rest van de app.
enum TimelineFormat {
    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "nl_NL")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
    private static let weekday: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "nl_NL")
        formatter.dateFormat = "EEEE d MMMM"
        return formatter
    }()

    static func time(_ date: Date) -> String { clock.string(from: date) }
    static func range(_ from: Date, _ to: Date) -> String { time(from) + "–" + time(to) }

    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) u" + (minutes % 60 == 0 ? "" : " \(minutes % 60) min")
    }

    static func day(_ date: Date) -> String {
        let calendar = Calendar.current
        let name = weekday.string(from: date)
        if calendar.isDateInToday(date) { return "Vandaag · " + name }
        if calendar.isDateInYesterday(date) { return "Gisteren · " + name }
        return name.prefix(1).uppercased() + name.dropFirst()
    }
}
