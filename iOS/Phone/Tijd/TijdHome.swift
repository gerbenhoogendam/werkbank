import SwiftData
import SwiftUI
import WerkbankCore

/// Tijd op de iPhone: wat er loopt (groot, live), daaronder vandaag of de week (per dag en per klant).
struct TijdHome: View {
    private enum Scope: Hashable { case vandaag, week }

    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    /// Regels van deze en vorige week (op `createdAt`; ingedeeld op het begin, zie `TijdDates.date(of:)`).
    @Query private var entries: [TimeEntry]
    @Query(filter: #Predicate<TimeEntry> { $0.statusRaw == "running" || $0.statusRaw == "paused" })
    private var active: [TimeEntry]

    @State private var scope: Scope = .vandaag
    @State private var editing: TimeEntry?
    /// De timer over het hele scherm.
    @State private var focused: TimeEntry?
    /// Stop gekozen op het volle scherm: na het sluiten de stopsheet openen (twee bladen tegelijk kan niet).
    @State private var stopAfterFocus: TimeEntry?
    /// Tijd schrijven zonder timer (in Etiket eerst kiezen tussen inspreken en typen).
    @State private var adding = false
    /// Glas: klant en case op de startkaart, en hoeveel minuten je al bezig bent (de schuif).
    @State private var startClient = ""
    @State private var startCase = ""
    @State private var startMinutes = 0.0
    @FocusState private var startFocus: StartField?
    private enum StartField { case client, caseTitle }
    /// Inspreken gekozen: na het sluiten van het keuzeblad de tijdinvoer openen.
    @State private var voiceAfterAdd = false

    init() {
        let since = TijdDates.monday(of: .now).addingTimeInterval(-7 * 86_400)
        _entries = Query(filter: #Predicate<TimeEntry> { $0.createdAt >= since }, sort: \TimeEntry.createdAt)
    }

    /// Lopende timers eerst (laatst gestart bovenaan), daarna gepauzeerde.
    private var activeSorted: [TimeEntry] {
        let running = active.filter { $0.status == .running }
            .sorted { ($0.lastStart ?? .distantPast) > ($1.lastStart ?? .distantPast) }
        let paused = active.filter { $0.status == .paused }
            .sorted { ($0.pausedAt ?? .distantPast) > ($1.pausedAt ?? .distantPast) }
        return running + paused
    }

    var body: some View {
        let activeEntries = activeSorted
        VStack(alignment: .leading, spacing: 12) {
            TimelineView(.periodic(from: .now, by: 30)) { timeline in
                PhHeader(eyebrow: "VANDAAG \(Billing.formatHM(todayTotal(at: timeline.date)))", title: "Tijd")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if activeEntries.isEmpty {
                        idleCard
                    } else {
                        ForEach(Array(activeEntries.enumerated()), id: \.element.id) { index, entry in
                            TijdTimerCard(entry: entry, large: index == 0) { focused = entry }
                        }
                    }
                    PhSegmented(items: [PhSegmented<Scope>.Item(value: .vandaag, title: "Vandaag"),
                                        PhSegmented<Scope>.Item(value: .week, title: "Week")],
                                selection: $scope)
                    switch scope {
                    case .vandaag: todayList
                    case .week: TijdWeekView(entries: weekEntries)
                    }
                }
                .padding(.horizontal, 16)
                .phFabClearance()
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
        }
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !Ph.isGlas {
                Button(Ph.caps("+ TIJD")) { adding = true }
                    .buttonStyle(PhPrimaryStyle())
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
                    .background(Ph.paper)
            }
        }
        // Glas: tijd toevoegen is de ronde blauwe plus rechtsonder, op dezelfde plek als in Mail en Agenda.
        .overlay(alignment: .bottomTrailing) {
            if Ph.isGlas {
                Button(action: write) {
                    Image(systemName: "plus").font(.system(size: 22, weight: .medium))
                }
                .buttonStyle(PhFabStyle())
                .accessibilityLabel("Tijd toevoegen")
                .padding(.trailing, PhSize.pad + 14)
                .padding(.bottom, 14)
            }
        }
        .phScreen()
        .phPanel(item: $editing) { entry in
            TijdEntryEditor(entry: entry) {
                editing = nil
                TimerService.discard(entry, in: context)
                appState.showToast("Tijdregel verwijderd")
            }
        }
        .phFlipCover(isPresented: $adding, onDismiss: {
            guard voiceAfterAdd else { return }
            voiceAfterAdd = false
            appState.timeEntry = .voice
        }) {
            TijdAddSheet(client: startClient, caseTitle: startCase, minutes: Int(startMinutes),
                         onSaved: clearStart) {
                voiceAfterAdd = true
                adding = false
            }
        }
        .fullScreenCover(item: $focused, onDismiss: {
            guard let entry = stopAfterFocus else { return }
            stopAfterFocus = nil
            if entry.status != .finished { appState.requestStop(entry, in: context) }
        }) { entry in
            TijdFocusView(entry: entry, todayTotal: { todayTotal(at: $0) }) {
                stopAfterFocus = entry
                focused = nil
            }
        }
    }

    // MARK: Niets loopt

    @ViewBuilder private var idleCard: some View {
        if Ph.isGlas { glasStartCard } else { etiketIdleCard }
    }

    /// Tijd schrijven met wat er al op de startkaart staat.
    private func write() {
        startFocus = nil
        adding = true
    }

    private func clearStart() {
        startClient = ""
        startCase = ""
        startMinutes = 0
    }

    /// Glas: klant, case en sinds wanneer op één kaart; daaronder schuiven om te starten, of met de pen meteen schrijven.
    private var glasStartCard: some View {
        let ready = !startClient.trimmingCharacters(in: .whitespaces).isEmpty
            || !startCase.trimmingCharacters(in: .whitespaces).isEmpty
        return VStack(spacing: PhSize.rowGap) {
            VStack(spacing: 0) {
                PhFieldRow(label: "Klant") {
                    TextField("", text: $startClient)
                        .font(Ph.text(PhSize.body))
                        .foregroundStyle(Ph.ink)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($startFocus, equals: .client)
                        .onSubmit { startFocus = .caseTitle }
                }
                PhFieldRow(label: "Case") {
                    TextField("", text: $startCase)
                        .font(Ph.text(PhSize.body))
                        .foregroundStyle(Ph.ink)
                        .submitLabel(.done)
                        .focused($startFocus, equals: .caseTitle)
                }
                sinceRow
            }
            .phFieldCard()
            HStack(spacing: PhSize.gap) {
                Button(action: write) { Image(systemName: "pencil") }
                    .buttonStyle(PhIconButtonStyle(size: PhSize.row))
                    .accessibilityLabel("Tijd schrijven")
                PhSlideToConfirm(label: "Schuif om te starten", enabled: ready) {
                    startFocus = nil
                    TimerService.startSupport(client: startClient, caseTitle: startCase,
                                              alreadyMinutes: Int(startMinutes), in: context)
                    clearStart()
                }
            }
        }
    }

    /// Te laat gestart: de schuif zet het begin tot twee uur terug, in stappen van vijf minuten.
    private var sinceRow: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                PhFieldLabel(text: "Sinds").phNameColumn()
                TimelineView(.periodic(from: .now, by: 15)) { timeline in
                    Text(startMinutes == 0 ? "Nu" : DutchDate.time(timeline.date.addingTimeInterval(-startMinutes * 60)))
                        .foregroundStyle(Ph.ink)
                }
                Spacer(minLength: 8)
                if startMinutes > 0 {
                    Text("+\(Int(startMinutes)) min").foregroundStyle(Ph.lime)
                }
            }
            .font(Ph.text(PhSize.body))
            .monospacedDigit()
            .frame(minHeight: PhSize.row)
            Slider(value: $startMinutes, in: 0...120, step: 5) { Text("Minuten eerder begonnen") }
                .accessibilityValue("\(Int(startMinutes)) minuten")
                .tint(Ph.lime)
                .padding(.bottom, 12)
        }
        .padding(.horizontal, 20)
        .sensoryFeedback(.selection, trigger: startMinutes)
    }

    private var etiketIdleCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            PhCaps(text: "Geen timer", size: 10, color: Ph.ink3)
            Text("0:00:00")
                .font(Ph.isGlas ? .geist(45, .semibold) : Ph.poster(56))
                .tracking(Ph.isGlas ? -2 : 0)
                .foregroundStyle(Ph.ink3)
                .padding(.bottom, Ph.isGlas ? 0 : -6)
            Button(Ph.caps("START")) { appState.timeEntry = .choose }
                .buttonStyle(PhPrimaryStyle())
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .phRaisedCard()
    }

    // MARK: Vandaag

    private var todayEntries: [TimeEntry] {
        entries.filter { $0.status == .finished && TijdDates.calendar.isDateInToday(TijdDates.date(of: $0)) }
            .sorted { TijdDates.date(of: $0) < TijdDates.date(of: $1) }
    }

    private func todayTotal(at now: Date) -> TimeInterval {
        var total = todayEntries.reduce(0.0) { $0 + $1.accumulated }
        for entry in active where TijdDates.calendar.isDate(TijdDates.date(of: entry), inSameDayAs: now) {
            total += entry.elapsed(at: now)
        }
        return total
    }

    @ViewBuilder private var todayList: some View {
        let list = todayEntries
        VStack(spacing: 0) {
            if list.isEmpty {
                PhCaps(text: Ph.empty("Nog niets vandaag"), size: 11, color: Ph.ink3)
                    .frame(maxWidth: .infinity, minHeight: 52)
            } else {
                ForEach(list) { entry in
                    Button {
                        editing = entry
                    } label: {
                        TijdEntryRow(entry: entry, isLast: entry.id == list.last?.id)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .phCard()
    }

    // MARK: Week

    private var weekEntries: [TimeEntry] {
        let monday = TijdDates.monday(of: .now)
        let next = monday.addingTimeInterval(7 * 86_400 + 3_600)
        return entries.filter {
            let date = TijdDates.date(of: $0)
            return date >= monday && date < TijdDates.calendar.startOfDay(for: next)
        }
    }
}

// MARK: - Datums

enum TijdDates {
    static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "nl_NL")
        cal.timeZone = .current
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        return cal
    }()

    static func monday(of date: Date) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    /// De dag van een regel: het eerste begin, anders het aanmaakmoment (zoals de week in Tijd schrijven).
    static func date(of entry: TimeEntry) -> Date { entry.firstStart ?? entry.createdAt }

    /// "09:30–10:15"
    static func range(of entry: TimeEntry) -> String {
        let start = entry.firstStart ?? entry.createdAt
        let end = entry.finishedAt ?? start.addingTimeInterval(entry.accumulated)
        return DutchDate.range(start, end)
    }
}

// MARK: - Lopende timer

/// Een lopende of gepauzeerde timer: de tijd groot en live, klant en omschrijving, pauze/hervat en stop.
struct TijdTimerCard: View {
    let entry: TimeEntry
    var large = true
    /// Tik op de kaart (niet op een knop): de timer over het hele scherm.
    var onOpen: (() -> Void)? = nil

    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState

    var body: some View {
        let running = entry.status == .running
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if running {
                    PhRect().fill(Ph.late).frame(width: 7, height: 7)
                }
                PhCaps(text: running ? "Loopt" : "Pauze", size: 10, color: running ? Ph.ink : Ph.ink3)
                Spacer(minLength: 8)
                if let start = entry.firstStart {
                    PhCaps(text: "Sinds \(DutchDate.time(start))", size: 10, color: Ph.ink2)
                }
            }
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                let hms = Billing.formatHMS(entry.elapsed(at: timeline.date))
                Group {
                    if Ph.isGlas {
                        // Canvas Glas: 45 pt, de seconden grijs.
                        (Text(hms.dropLast(3)).foregroundStyle(running ? Ph.ink : Ph.ink2)
                            + Text(hms.suffix(3)).foregroundStyle(Ph.ink3))
                            .font(.geist(large ? 45 : 30, .semibold))
                            .tracking(large ? -2 : -1)
                            .contentTransition(.numericText())
                    } else {
                        Text(hms)
                            .font(Ph.poster(large ? 56 : 36))
                            .foregroundStyle(running ? Ph.ink : Ph.ink2)
                            .padding(.bottom, large ? -6 : -3)
                    }
                }
                .monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 3) {
                PhCaps(text: entry.client, size: 10.5, color: Ph.tag)
                if !entry.title.isEmpty {
                    Text(entry.title)
                        .font(Ph.text(15, .semibold))
                        .foregroundStyle(Ph.ink)
                        .lineLimit(2)
                }
                if !entry.workDescription.isEmpty {
                    Text(entry.workDescription)
                        .font(Ph.text(13))
                        .foregroundStyle(Ph.ink2)
                        .lineLimit(2)
                }
            }
            if Ph.isGlas {
                // Glas: pauze als rond knopje, stoppen met schuiven (daarna vul je de details in).
                HStack(spacing: PhSize.gap) {
                    Button {
                        if running {
                            TimerService.pause(entry, in: context)
                        } else {
                            TimerService.start(entry, in: context)
                        }
                    } label: {
                        Image(systemName: running ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(PhIconButtonStyle(size: 56))
                    .accessibilityLabel(running ? "Pauze" : "Hervat")
                    PhSlideToConfirm(label: "Schuif om te stoppen", icon: "stop.fill", fill: Ph.stopFill, height: 56) { appState.requestStop(entry, in: context) }
                }
            } else {
            HStack(spacing: 8) {
                Button(Ph.caps(running ? "PAUZE" : "HERVAT")) {
                    if running {
                        TimerService.pause(entry, in: context)
                    } else {
                        TimerService.start(entry, in: context)
                    }
                }
                .buttonStyle(PhSecondaryStyle())
                Button(Ph.caps("STOP")) { appState.requestStop(entry, in: context) }
                    .buttonStyle(PhInkStyle())
            }
            }
        }
        .padding(Ph.isGlas ? 20 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .phRaisedCard()
        .contentShape(PhRect())
        .onTapGesture { onOpen?() }
        .accessibilityAction(named: Text("Volledig scherm")) { onOpen?() }
    }
}

// MARK: - Regel

/// Eén afgeronde regel: tijd, klant, omschrijving en de duur groot.
struct TijdEntryRow: View {
    let entry: TimeEntry
    let isLast: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(TijdDates.range(of: entry))
                        .font(Ph.text(11))
                        .monospacedDigit()
                        .foregroundStyle(Ph.ink2)
                    PhCaps(text: entry.client, size: 10, color: Ph.tag)
                }
                Text(entry.title.isEmpty ? entry.workDescription : entry.title)
                    .font(Ph.text(14, .semibold))
                    .foregroundStyle(Ph.ink)
                    .lineLimit(1)
                if !entry.title.isEmpty && !entry.workDescription.isEmpty && entry.workDescription != entry.title {
                    Text(entry.workDescription)
                        .font(Ph.text(12))
                        .foregroundStyle(Ph.ink2)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text(Billing.formatHM(entry.accumulated))
                    .font(Ph.poster(28))
                    .foregroundStyle(entry.isWritten ? Ph.ink3 : Ph.ink)
                if entry.isWritten {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Ph.tag)
                        .accessibilityLabel("Geschreven")
                }
            }
        }
        // Glas: dezelfde 20 als de velden erboven.
        .padding(.horizontal, Ph.isGlas ? 20 : 14)
        .padding(.vertical, Ph.isGlas ? 12 : 10)
        .overlay(alignment: .bottom) {
            if !isLast { PhRect().fill(Ph.hair).frame(height: 1).padding(.leading, Ph.isGlas ? 20 : 0) }
        }
        .contentShape(PhRect())
    }
}

// MARK: - Week

/// De week: een staaf per werkdag (vandaag limoen) en de totalen per klant.
struct TijdWeekView: View {
    let entries: [TimeEntry]

    private struct Day: Identifiable {
        let date: Date
        let seconds: TimeInterval
        var id: Date { date }
    }

    private func seconds(_ entry: TimeEntry, now: Date) -> TimeInterval {
        entry.status == .finished ? entry.accumulated : entry.elapsed(at: now)
    }

    var body: some View {
        let now = Date()
        let monday = TijdDates.monday(of: now)
        let allDays: [Day] = (0..<7).map { offset in
            let date = TijdDates.calendar.date(byAdding: .day, value: offset, to: monday) ?? monday
            let total = entries.filter { TijdDates.calendar.isDate(TijdDates.date(of: $0), inSameDayAs: date) }
                .reduce(0.0) { $0 + seconds($1, now: now) }
            return Day(date: date, seconds: total)
        }
        // Weekend alleen als er tijd op staat.
        let days = allDays.enumerated().filter { $0.offset < 5 || $0.element.seconds > 0 }.map(\.element)
        let total = allDays.reduce(0.0) { $0 + $1.seconds }
        var perClient: [String: TimeInterval] = [:]
        for entry in entries { perClient[entry.client, default: 0] += seconds(entry, now: now) }
        let clients = perClient.filter { $0.value > 0 }.sorted { $0.value > $1.value }

        return VStack(alignment: .leading, spacing: 14) {
            bars(days, total: total)
            clientTotals(clients)
        }
    }

    private func bars(_ days: [Day], total: TimeInterval) -> some View {
        let maxValue = max(days.map(\.seconds).max() ?? 0, 3_600)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .lastTextBaseline) {
                PhCaps(text: "Week \(DutchDate.isoWeek(.now))", size: 11, color: Ph.tag)
                Spacer()
                Text(Billing.formatHM(total))
                    .font(Ph.poster(34))
                    .foregroundStyle(Ph.ink)
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(days) { day in
                    let today = TijdDates.calendar.isDateInToday(day.date)
                    VStack(spacing: 4) {
                        Text(day.seconds > 0 ? Billing.formatHM(day.seconds) : "")
                            .font(Ph.text(10, .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Ph.ink2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        if Ph.isGlas {
                            // Glas: ronde staven zonder rand; een lege dag is een zacht streepje.
                            let height = max(6, 120 * CGFloat(day.seconds / maxValue))
                            PhRect(radius: min(14, height / 2))
                                .fill(day.seconds > 0 ? (today ? Ph.lime : Ph.ink) : Ph.ink.opacity(0.08))
                                .frame(height: height)
                        } else {
                        PhRect()
                            .fill(today ? Ph.lime : Ph.ink)
                            .frame(height: max(2, 120 * CGFloat(day.seconds / maxValue)))
                            .overlay {
                                if today { PhRect().strokeBorder(Ph.bar, lineWidth: 1) }
                            }
                        }
                        Text(DutchDate.weekdayShort(day.date).phCaps)
                            .font(Ph.text(9.5, .semibold))
                            .phTracking(1.2)
                            .foregroundStyle(today ? Ph.ink : Ph.ink2)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 160, alignment: .bottom)
        }
        .padding(Ph.isGlas ? 20 : 14)
        .phCard()
    }

    private func clientTotals(_ clients: [(key: String, value: TimeInterval)]) -> some View {
        let maxValue = max(clients.first?.value ?? 0, 1)
        return VStack(alignment: .leading, spacing: 8) {
            PhCaps(text: "Per klant", size: 11, color: Ph.tag)
            VStack(spacing: 0) {
                if clients.isEmpty {
                    PhCaps(text: Ph.empty("Nog niets deze week"), size: 11, color: Ph.ink3)
                        .frame(maxWidth: .infinity, minHeight: 52)
                } else {
                    ForEach(Array(clients.enumerated()), id: \.offset) { index, item in
                        HStack(spacing: 10) {
                            PhCaps(text: item.key, size: 10.5, color: Ph.ink)
                                .frame(width: 104, alignment: .leading)
                            GeometryReader { geo in
                                PhRect()
                                    .fill(Ph.ink.opacity(Ph.isGlas ? 0.75 : 1))
                                    .frame(width: max(Ph.isGlas ? 8 : 2, geo.size.width * CGFloat(item.value / maxValue)),
                                           height: Ph.isGlas ? 8 : 10)
                                    .frame(maxHeight: .infinity, alignment: .center)
                            }
                            .frame(height: 14)
                            Text(Billing.formatHM(item.value))
                                .font(Ph.poster(22))
                                .foregroundStyle(Ph.ink)
                                .frame(width: 52, alignment: .trailing)
                        }
                        .padding(.horizontal, Ph.isGlas ? 20 : 14)
                        .frame(minHeight: Ph.isGlas ? PhSize.row : 44)
                        .overlay(alignment: .bottom) {
                            if index < clients.count - 1 {
                                PhRect().fill(Ph.hair).frame(height: 1).padding(.leading, Ph.isGlas ? 20 : 0)
                            }
                        }
                    }
                }
            }
            .phCard()
        }
    }
}
