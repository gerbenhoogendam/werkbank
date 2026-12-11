import Foundation
import SwiftData
import WerkbankCore

/// Alle timerlogica. Er kunnen tot drie timers tegelijk lopen (zaken lopen soms door elkaar); alles rekent met
/// tijdstempels.
@MainActor
enum TimerService {
    static let noClient = "Geen klant"
    static let maxRunning = 3

    // MARK: Opvragen

    static func allEntries(in context: ModelContext) -> [TimeEntry] {
        (try? context.fetch(FetchDescriptor<TimeEntry>())) ?? []
    }

    static func runningEntries(in context: ModelContext) -> [TimeEntry] {
        let running = FetchDescriptor<TimeEntry>(predicate: #Predicate { $0.statusRaw == "running" })
        return (try? context.fetch(running)) ?? []
    }

    // MARK: Start / pauze / hervat

    /// Start een timer, of hervat hem. Lopen er al drie, dan gaat de langst niet herstarte op pauze.
    static func start(_ entry: TimeEntry, in context: ModelContext, now: Date = .now) {
        guard entry.status != .finished, entry.status != .running else { return }

        let others = runningEntries(in: context)
            .filter { $0.id != entry.id }
            .sorted { ($0.lastStart ?? .distantPast) < ($1.lastStart ?? .distantPast) }
        for other in others.prefix(max(0, others.count - maxRunning + 1)) {
            pause(other, in: context, now: now)
        }

        if entry.status == .paused, let pausedAt = entry.pausedAt {
            entry.pausedTotal += max(0, now.timeIntervalSince(pausedAt))
        }
        entry.pausedAt = nil
        entry.runningSince = now
        entry.lastStart = now
        if entry.firstStart == nil { entry.firstStart = now }
        entry.status = .running
        save(context)
    }

    static func pause(_ entry: TimeEntry, in context: ModelContext, now: Date = .now) {
        guard entry.status == .running, let since = entry.runningSince else { return }
        entry.accumulated += max(0, now.timeIntervalSince(since))
        entry.runningSince = nil
        entry.pausedAt = now
        entry.interruptions += 1
        entry.status = .paused
        save(context)
    }

    // MARK: Stoppen

    /// Bevriest de timer voor de stopsheet en geeft de standaard-eindtijd terug:
    /// "nu", of het pauzemoment als de timer al gepauzeerd was. Dit telt niet als onderbreking.
    /// Annuleren van de sheet laat de regel dus gepauzeerd achter.
    static func freezeForStop(_ entry: TimeEntry, in context: ModelContext, now: Date = .now) -> Date {
        switch entry.status {
        case .running:
            if let since = entry.runningSince {
                entry.accumulated += max(0, now.timeIntervalSince(since))
            }
            entry.runningSince = nil
            entry.pausedAt = now
            entry.status = .paused
            save(context)
            return now
        case .paused:
            return entry.pausedAt ?? now
        default:
            return now
        }
    }

    /// Rondt de regel af. `subtracted` is de eindtijdcorrectie uit `EndTimeCorrection`.
    /// - Parameters:
    ///   - subtracted: eindtijdcorrectie (tijd die er aan het eind af gaat).
    ///   - startAdjust: begintijdcorrectie (positief = eerder begonnen, negatief = later); `newFirstStart` wordt dan de begintijd.
    ///   - correction: gewerkt min te factureren (negatief als er meer gefactureerd wordt); de gemeten tijd blijft
    ///     staan.
    static func finish(_ entry: TimeEntry, description: String, end: Date, subtracted: TimeInterval,
                       startAdjust: TimeInterval = 0, newFirstStart: Date? = nil, correction: TimeInterval = 0,
                       caseTitle: String? = nil, client: String? = nil,
                       in context: ModelContext) {
        // Case (korte omschrijving) en klant zoals ze in het boekhoudpakket komen.
        if let caseTitle, !caseTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            entry.title = caseTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let client { entry.client = normalized(client) }
        entry.accumulated = max(0, entry.accumulated - subtracted + startAdjust)
        if let newFirstStart { entry.firstStart = newFirstStart }
        entry.correctionSeconds = correction
        entry.workDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.runningSince = nil
        entry.pausedAt = nil
        entry.finishedAt = end
        entry.status = .finished
        save(context)
    }

    // MARK: Aanmaken

    /// Timerknop op een kaart: hervat een bestaande, niet-afgeronde regel voor die kaart, anders nieuw.
    @discardableResult
    static func startTimer(for card: TodoCard, in context: ModelContext) -> TimeEntry {
        let existing = allEntries(in: context).first { $0.todoID == card.id && $0.status != .finished }
        let entry = existing ?? {
            let e = TimeEntry(title: card.title, client: card.clientLabel ?? noClient, source: .todo, todoID: card.id)
            context.insert(e)
            return e
        }()
        start(entry, in: context)
        return entry
    }

    @discardableResult
    /// `alreadyMinutes`: zoveel minuten staan er al op; de timer telt daarop verder (begonnen zoveel minuten geleden).
    static func startSupport(client: String, caseTitle: String, performed: String = "", alreadyMinutes: Int = 0,
                             in context: ModelContext, now: Date = .now) -> TimeEntry {
        let entry = TimeEntry(title: caseTitle, client: normalized(client), source: .support)
        entry.workDescription = performed
        if alreadyMinutes > 0 {
            entry.accumulated = Double(alreadyMinutes) * 60
            entry.firstStart = now.addingTimeInterval(-entry.accumulated)
        }
        context.insert(entry)
        start(entry, in: context, now: now)
        return entry
    }

    /// Direct een afgeronde supportregel met vaste duur.
    @discardableResult
    static func logSupport(client: String, caseTitle: String, performed: String, minutes: Int,
                           in context: ModelContext, now: Date = .now) -> TimeEntry {
        let entry = TimeEntry(title: caseTitle, client: normalized(client), source: .support)
        let start = now.addingTimeInterval(-Double(minutes) * 60)
        entry.accumulated = Double(minutes) * 60
        entry.firstStart = start
        entry.lastStart = start
        entry.finishedAt = now
        entry.workDescription = performed
        entry.status = .finished
        context.insert(entry)
        save(context)
        return entry
    }

    /// Tijd die al aan een to-do besteed is voordat de kaart in Werkbank kwam (bijv. een gesprek over de mail):
    /// direct een afgeronde regel met die duur, gekoppeld aan de kaart.
    @discardableResult
    static func logPriorTime(for card: TodoCard, minutes: Int, in context: ModelContext,
                             now: Date = .now) -> TimeEntry {
        let entry = TimeEntry(title: card.title, client: normalized(card.clientLabel ?? ""),
                              source: .todo, todoID: card.id)
        let start = now.addingTimeInterval(-Double(minutes) * 60)
        entry.accumulated = Double(minutes) * 60
        entry.firstStart = start
        entry.lastStart = start
        entry.finishedAt = now
        entry.workDescription = card.title
        entry.status = .finished
        context.insert(entry)
        save(context)
        return entry
    }

    /// Agenda-afspraak als afgeronde tijdregel. Geeft `nil` terug als de afspraak al is toegevoegd.
    @discardableResult
    static func addCalendarEvent(_ event: AgendaEvent, in context: ModelContext) -> TimeEntry? {
        if allEntries(in: context).contains(where: { $0.externalID == event.id }) { return nil }
        let entry = TimeEntry(title: event.title, client: normalized(event.calendarTitle), source: .calendar)
        entry.accumulated = max(0, event.end.timeIntervalSince(event.start))
        entry.firstStart = event.start
        entry.lastStart = event.start
        entry.finishedAt = event.end
        entry.workDescription = event.title
        entry.externalID = event.id
        entry.status = .finished
        context.insert(entry)
        save(context)
        let snapshot = TimeEntrySnapshot(entry)
        UndoCenter.shared.record("Afspraak naar Tijd schrijven", undo: {
            if let entry = TimerService.entry(withID: snapshot.id, in: context) {
                context.delete(entry)
                save(context)
            }
        }, redo: { snapshot.recreate(in: context) })
        return entry
    }

    /// Eén regel opzoeken zonder alle tijdregels (ook de geschreven) in te lezen.
    static func entry(withID id: UUID, in context: ModelContext) -> TimeEntry? {
        var descriptor = FetchDescriptor<TimeEntry>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    static func setWritten(_ entry: TimeEntry, _ value: Bool, in context: ModelContext) {
        guard entry.status == .finished, entry.isWritten != value else { return }
        entry.isWritten = value
        save(context)
        let id = entry.id
        let set: @MainActor (Bool) -> Void = { flag in
            guard let entry = TimerService.entry(withID: id, in: context) else { return }
            entry.isWritten = flag
            save(context)
        }
        UndoCenter.shared.record(value ? "Als geschreven markeren" : "Markering geschreven weghalen",
                                 undo: { set(!value) }, redo: { set(value) })
    }

    // MARK: Hulpjes

    static func validDescription(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3
    }

    static func normalized(_ client: String) -> String {
        let trimmed = client.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? noClient : trimmed
    }

    static func save(_ context: ModelContext) {
        try? context.save()
    }

    /// Zet een regel op een andere dag of tijd (`createdAt`, wat de lijst toont): start en einde schuiven even ver mee,
    /// zodat de week, de dagafsluiting en de export hem op de nieuwe dag tellen. De gemeten tijd blijft gelijk. Het
    /// pauzemoment van een gepauzeerde timer blijft staan (daarmee wordt bij hervatten de pauze uitgerekend).
    static func move(_ entry: TimeEntry, to date: Date) {
        let delta = date.timeIntervalSince(entry.createdAt)
        guard delta != 0, entry.status != .running else { return }
        entry.createdAt = date
        entry.firstStart = entry.firstStart?.addingTimeInterval(delta)
        entry.lastStart = entry.lastStart?.addingTimeInterval(delta)
        entry.finishedAt = entry.finishedAt?.addingTimeInterval(delta)
    }

    /// Te factureren uren van een afgeronde regel.
    static func billedHours(_ entry: TimeEntry) -> Double {
        Billing.billedHours(seconds: max(0, entry.accumulated - entry.correctionSeconds),
                            unitMinutes: AppSettings.roundingMinutes)
    }

    /// Verwijdert een tijdregel zonder die te bewaren (bijv. vanuit de stopsheet).
    static func discard(_ entry: TimeEntry, in context: ModelContext) {
        let snapshot = TimeEntrySnapshot(entry)
        context.delete(entry)
        save(context)
        UndoCenter.shared.record("Tijdregel verwijderen", undo: { snapshot.recreate(in: context) }, redo: {
            if let entry = TimerService.entry(withID: snapshot.id, in: context) {
                context.delete(entry)
                save(context)
            }
        })
    }

    /// Som van afgeronde, niet-geschreven regels.
    static func outstandingHours(_ entries: [TimeEntry]) -> Double {
        entries.filter { $0.status == .finished && !$0.isWritten }.reduce(0) { $0 + billedHours($1) }
    }
}
