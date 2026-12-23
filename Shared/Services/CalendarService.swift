import EventKit
import WerkbankCore
import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct AgendaCalendar: Identifiable, Hashable {
    let id: String
    /// De eigen naam uit Voorkeuren, anders die van de agenda zelf.
    var title: String
    let color: Color
    let allowsModifications: Bool
    /// De naam van de agenda zelf (in de Agenda-app).
    var originalTitle = ""
}

struct AgendaEvent: Identifiable, Hashable {
    /// Stabiel per afspraak-voorkomen (herhalende afspraken delen een eventIdentifier).
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let calendarID: String
    let calendarTitle: String
    let color: Color
    /// Nodig om dezelfde afspraak later in EventKit terug te vinden (verplaatsen naar een andere agenda).
    let eventIdentifier: String
    let isRecurring: Bool
    let location: String?
    let notes: String?
    let url: URL?
    let organizer: String?
    let attendees: [String]
    /// De afspraak in Google Agenda (of de dag); nil als de agenda niet van Google is.
    var googleLink: URL? = nil

    /// Een afspraak in de agenda "Vrije dagen" die vóór 7 uur begint (notities voor 's nachts en vroeg): de agenda
    /// laat die weg, de rest van de dag staat er gewoon.
    var isEarlyDayOff: Bool {
        !Klantversie.aan && !isAllDay && calendarTitle.caseInsensitiveCompare("Vrije dagen") == .orderedSame
            && Calendar.current.component(.hour, from: start) < 7
    }
}

extension AgendaEvent {
    /// Dezelfde afspraak op een andere tijd (het voorbeeldblok tijdens het slepen).
    func with(start: Date, end: Date) -> AgendaEvent {
        AgendaEvent(id: id, title: title, start: start, end: end, isAllDay: isAllDay, calendarID: calendarID,
                    calendarTitle: calendarTitle, color: color, eventIdentifier: eventIdentifier,
                    isRecurring: isRecurring, location: location, notes: notes, url: url, organizer: organizer,
                    attendees: attendees)
    }
}

/// EventKit-laag. `revision` verhoogt bij elke `EKEventStoreChanged`, zodat views live meebewegen.
@MainActor
@Observable
final class CalendarService {
    static let shared = CalendarService()

    private(set) var status: EKAuthorizationStatus
    private(set) var calendars: [AgendaCalendar] = []
    private(set) var revision = 0 {
        didSet { eventCache.removeAll(); cacheOrder.removeAll() }
    }

    @ObservationIgnored private let store = EKEventStore()
    /// Opgehaalde afspraken per periode, tot er iets verandert (`revision`). De agenda vraagt ze bij elke
    /// herberekening van de weergave op; zo gaat dat niet telkens naar EventKit.
    @ObservationIgnored private var eventCache: [EventQuery: [AgendaEvent]] = [:]
    /// Volgorde van gebruik: bij te veel gaat de oudste eruit (niet alles: dan moest bij doorklikken alles opnieuw,
    /// ook de 60 dagen van de tijdlijn, midden in de animatie).
    @ObservationIgnored private var cacheOrder: [EventQuery] = []
    @ObservationIgnored private var changeTask: Task<Void, Never>?
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?
    /// Wat `eventsInBackground` nu ophaalt: wie intussen hetzelfde vraagt (doortypen in het zoeken) wacht mee.
    @ObservationIgnored private var fetching: [EventQuery: (revision: Int, task: Task<[AgendaEvent], Never>)] = [:]

    private struct EventQuery: Hashable {
        let start: Date
        let end: Date
        let hidden: Set<String>
    }
    @ObservationIgnored private var observer: NSObjectProtocol?

    var hasAccess: Bool { TestMode.isOn || status == .fullAccess }
    var isDenied: Bool { status == .denied || status == .restricted }

    /// Testmodus (`-memoryStore`): een verzonnen agenda in het geheugen in plaats van EventKit.
    @ObservationIgnored private var testEvents: [AgendaEvent] = []

    private init() {
        status = EKEventStore.authorizationStatus(for: .event)
        if TestMode.isOn {
            testEvents = TestData.events()
            calendars = TestData.calendars
            return
        }
        reloadCalendars()
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.storeChanged() }
        }
    }

    // MARK: Toegang

    func requestAccess() async {
        guard !TestMode.isOn else { return }
        do { _ = try await store.requestFullAccessToEvents() } catch { /* status hieronder bepaalt de UI */ }
        status = EKEventStore.authorizationStatus(for: .event)
        reloadCalendars()
        revision += 1
    }

    func refreshStatus() {
        guard !TestMode.isOn else { return }
        store.refreshSourcesIfNecessary()
        let new = EKEventStore.authorizationStatus(for: .event)
        guard new != status else { return }
        status = new
        reloadCalendars()
        revision += 1
    }

    /// Tijdens synchroniseren komen wijzigingen vaak in een reeks: één keer verversen, 250 ms na de laatste.
    private func storeChanged() {
        changeTask?.cancel()
        changeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, !Task.isCancelled else { return }
            self.reloadCalendars()
            // Wat in het geheugen stond eerst buiten de hoofddraad opnieuw ophalen en dan pas wisselen. Anders haalde na
            // elke synchronisatie elke weergave (week, buren, maand, tijdlijn) zijn afspraken op de hoofddraad op.
            let revisionAtStart = self.revision
            var fresh: [(EventQuery, [AgendaEvent])] = []
            for query in self.cacheOrder {
                let events = await self.fetchEventsInBackground(from: query.start, to: query.end,
                                                                hiddenCalendarIDs: query.hidden)
                guard !Task.isCancelled else { return }
                fresh.append((query, events))
            }
            // Intussen zelf iets gewijzigd: dat heeft het geheugen al geleegd en de weergaven halen alles vers op.
            guard self.revision == revisionAtStart else { return }
            self.revision += 1
            for (query, events) in fresh { self.remember(query, events) }
        }
    }

    /// Per agenda een naam die op elke Mac gelijk is ("account|agenda"); de id's verschillen per Mac.
    func calendarKeys() -> [String: String] {
        guard hasAccess else { return [:] }
        var keys: [String: String] = [:]
        for calendar in store.calendars(for: .event) {
            keys[calendar.calendarIdentifier] = "\(calendar.source?.title ?? "")|\(calendar.title)"
        }
        return keys
    }

    /// Na het overnemen van voorkeuren van een andere Mac (kleuren, verborgen agenda's).
    func settingsChanged() {
        CalendarColors.reload()
        reloadCalendars()
        revision += 1
    }

    // MARK: Testmodus

    private func testCalendar(_ id: String) -> AgendaCalendar {
        calendars.first { $0.id == id } ?? TestData.calendars[0]
    }

    private func testEvent(_ edit: EventEdit) -> AgendaEvent {
        TestData.event(title: edit.title, start: edit.start, end: edit.end, allDay: edit.isAllDay,
                       place: edit.location.isEmpty ? nil : edit.location, calendar: testCalendar(edit.calendarID),
                       notes: edit.notes.isEmpty ? nil : edit.notes)
    }

    @discardableResult
    private func testReplace(_ event: AgendaEvent, with new: AgendaEvent?) -> (@MainActor () -> Void)? {
        testEvents.removeAll { $0.eventIdentifier == event.eventIdentifier }
        if let new { testEvents.append(new) }
        revision += 1
        return new.map { new in { [weak self] in self?.testReplace(new, with: event) } }
    }

    private func reloadCalendars() {
        let source: [AgendaCalendar]
        if TestMode.isOn {
            source = TestData.calendars
        } else {
            guard hasAccess else { calendars = []; return }
            source = store.calendars(for: .event)
                .map { AgendaCalendar(id: $0.calendarIdentifier, title: $0.title,
                                      color: CalendarColors.color(for: $0.calendarIdentifier) ?? Color(cgColor: $0.cgColor), allowsModifications: $0.allowsContentModifications) }
        }
        let named = source
            .map { calendar in
                var named = calendar
                named.originalTitle = calendar.title
                named.title = CalendarNames.name(for: calendar.id) ?? calendar.title
                return named
            }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        let order = (UserDefaults.standard.string(forKey: SettingsKey.agendaOrder) ?? "").split(separator: ",").map(String.init)
        calendars = ColumnOrdering.ordered(named, saved: order, key: \.id)
    }

    // MARK: Lezen

    /// `prefetchNeighbors`: de periode ervoor en erna alvast ophalen (alleen de agenda zelf, die bladert per week of
    /// maand; andere vragers hebben willekeurige periodes). `step`: hoeveel dagen een stap verschuift, als dat niet de
    /// lengte van de periode is (een werkweek van 5 dagen bladert per 7; anders komt de buur nooit uit het geheugen
    /// en haalt elke stap EventKit op de hoofdthread op).
    func events(from start: Date, to end: Date, hiddenCalendarIDs: Set<String>,
                prefetchNeighbors: Bool = false, step: Int? = nil) -> [AgendaEvent] {
        guard hasAccess else { return [] }
        let key = EventQuery(start: start, end: end, hidden: hiddenCalendarIDs)
        if let cached = eventCache[key] {
            cacheOrder.removeAll { $0 == key }
            cacheOrder.append(key)
            if prefetchNeighbors { self.prefetchNeighbors(of: key, step: step) }
            return cached
        }
        let result = fetchEvents(from: start, to: end, hiddenCalendarIDs: hiddenCalendarIDs)
        remember(key, result)
        if prefetchNeighbors { self.prefetchNeighbors(of: key, step: step) }
        return result
    }

    /// Als `events`, maar een periode die nog niet in het geheugen staat wordt buiten de hoofddraad opgehaald (het
    /// zoeken vraagt 300 dagen).
    func eventsInBackground(from start: Date, to end: Date, hiddenCalendarIDs: Set<String>) async -> [AgendaEvent] {
        guard hasAccess else { return [] }
        let key = EventQuery(start: start, end: end, hidden: hiddenCalendarIDs)
        if let cached = eventCache[key] { return cached }
        let revisionAtStart = revision
        if let running = fetching[key], running.revision == revisionAtStart { return await running.task.value }
        let task = Task { await fetchEventsInBackground(from: start, to: end, hiddenCalendarIDs: hiddenCalendarIDs) }
        fetching[key] = (revisionAtStart, task)
        let found = await task.value
        if fetching[key]?.revision == revisionAtStart { fetching[key] = nil }
        if revision == revisionAtStart { remember(key, found) }
        return found
    }

    /// Komt deze periode meteen (uit het geheugen, of niets zonder toegang)? Zo niet, dan duurt `eventsInBackground` even.
    func isReady(from start: Date, to end: Date, hiddenCalendarIDs: Set<String>) -> Bool {
        !hasAccess || eventCache[EventQuery(start: start, end: end, hidden: hiddenCalendarIDs)] != nil
    }

    private func remember(_ key: EventQuery, _ events: [AgendaEvent]) {
        eventCache[key] = events
        cacheOrder.removeAll { $0 == key }
        cacheOrder.append(key)
        while cacheOrder.count > 16 { eventCache[cacheOrder.removeFirst()] = nil }
    }

    /// De periode ervoor en erna alvast ophalen, even na het tekenen: vorige en volgende week komen dan uit het geheugen.
    /// Alleen als er nog een buur ontbreekt en er niet al een ophaalronde wacht (de agenda vraagt dit bij elke weergave).
    private func prefetchNeighbors(of key: EventQuery, step: Int?) {
        guard prefetchTask == nil else { return }
        let calendar = Calendar.current
        guard let days = calendar.dateComponents([.day], from: key.start, to: key.end).day, days > 0, days <= 42 else { return }
        let step = step ?? days
        let neighbors = [step, -step].compactMap { offset -> EventQuery? in
            guard let start = calendar.date(byAdding: .day, value: offset, to: key.start),
                  let end = calendar.date(byAdding: .day, value: offset, to: key.end) else { return nil }
            return EventQuery(start: start, end: end, hidden: key.hidden)
        }.filter { eventCache[$0] == nil }
        guard !neighbors.isEmpty else { return }
        let revisionAtStart = revision
        prefetchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            defer { self?.prefetchTask = nil }
            for neighbor in neighbors {
                guard let self, self.revision == revisionAtStart else { return }
                if self.eventCache[neighbor] == nil {
                    // Buiten de hoofdthread: dit valt midden in het inschuiven van een nieuwe week, en EventKit kan
                    // bij een volle agenda even duren (dan haperde de animatie).
                    let found = await self.fetchEventsInBackground(from: neighbor.start, to: neighbor.end,
                                                                   hiddenCalendarIDs: neighbor.hidden)
                    guard self.revision == revisionAtStart else { return }
                    self.remember(neighbor, found)
                }
            }
        }
    }

    /// Een periode alvast buiten de hoofdthread ophalen: de agenda doet dit terwijl de oude week wegschuift, zodat een
    /// verre week (tijdlijn, Vandaag) bij het wisselen al in het geheugen staat en EventKit de wissel niet ophoudt.
    func prefetch(from start: Date, to end: Date, hiddenCalendarIDs: Set<String>) {
        let key = EventQuery(start: start, end: end, hidden: hiddenCalendarIDs)
        guard hasAccess, eventCache[key] == nil else { return }
        let revisionAtStart = revision
        Task { @MainActor [weak self] in
            guard let self else { return }
            let found = await self.fetchEventsInBackground(from: start, to: end, hiddenCalendarIDs: hiddenCalendarIDs)
            guard self.revision == revisionAtStart, self.eventCache[key] == nil else { return }
            self.remember(key, found)
        }
    }

    private func fetchEvents(from start: Date, to end: Date, hiddenCalendarIDs: Set<String>) -> [AgendaEvent] {
        if TestMode.isOn {
            return testEvents
                .filter { $0.start < end && $0.end > start && !hiddenCalendarIDs.contains($0.calendarID) }
                .sorted { $0.start < $1.start }
        }
        let visible = store.calendars(for: .event).filter { !hiddenCalendarIDs.contains($0.calendarIdentifier) }
        guard !visible.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: visible)
        return Self.agendaEvents(store.events(matching: predicate), colors: Self.colors(of: visible))
    }

    private func fetchEventsInBackground(from start: Date, to end: Date, hiddenCalendarIDs: Set<String>) async -> [AgendaEvent] {
        if TestMode.isOn { return fetchEvents(from: start, to: end, hiddenCalendarIDs: hiddenCalendarIDs) }
        let visible = store.calendars(for: .event).filter { !hiddenCalendarIDs.contains($0.calendarIdentifier) }
        guard !visible.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: visible)
        let colors = Self.colors(of: visible)
        let store = self.store
        return await Task.detached(priority: .userInitiated) {
            Self.agendaEvents(store.events(matching: predicate), colors: colors)
        }.value
    }

    /// De kleur per agenda (eigen kleur uit Voorkeuren, anders die van de agenda zelf).
    private static func colors(of calendars: [EKCalendar]) -> [String: Color] {
        Dictionary(calendars.map { ($0.calendarIdentifier, CalendarColors.color(for: $0.calendarIdentifier) ?? Color(cgColor: $0.cgColor)) },
                   uniquingKeysWith: { a, _ in a })
    }

    nonisolated private static func agendaEvents(_ events: [EKEvent], colors: [String: Color]) -> [AgendaEvent] {
        events
            .map { event in
                AgendaEvent(
                    id: "\(event.eventIdentifier ?? UUID().uuidString)|\(event.startDate.timeIntervalSince1970)",
                    title: event.title ?? "(zonder titel)",
                    start: event.startDate,
                    end: event.endDate,
                    isAllDay: event.isAllDay,
                    calendarID: event.calendar.calendarIdentifier,
                    calendarTitle: event.calendar.title,
                    color: colors[event.calendar.calendarIdentifier] ?? Color(cgColor: event.calendar.cgColor),
                    eventIdentifier: event.eventIdentifier ?? "",
                    isRecurring: event.hasRecurrenceRules,
                    location: event.location?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty,
                    notes: event.notes?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty,
                    url: event.url,
                    organizer: event.organizer?.name,
                    attendees: (event.attendees ?? []).compactMap { $0.name },
                    googleLink: googleLink(for: event)
                )
            }
            .sorted { $0.start < $1.start }
    }

    /// De afspraak in Google Agenda, of de dag als er geen UID is; nil als de agenda niet via Google loopt.
    nonisolated private static func googleLink(for event: EKEvent) -> URL? {
        // shortcut: het CalDAV-pad van een agenda is niet openbaar (`externalID`); valt het weg, dan is er geen knop.
        let key = "externalID"
        guard let calendar = event.calendar, calendar.responds(to: NSSelectorFromString(key)),
              let path = calendar.value(forKey: key) as? String,
              let calendarID = GoogleCalendarLink.calendarID(fromPath: path) else { return nil }
        let repeating = event.hasRecurrenceRules || event.isDetached
        return GoogleCalendarLink.event(uid: event.calendarItemExternalIdentifier ?? "", calendarID: calendarID,
                                        occurrence: repeating ? event.occurrenceDate : nil, allDay: event.isAllDay)
            ?? GoogleCalendarLink.day(event.startDate)
    }

    // MARK: Schrijven

    var writableCalendars: [AgendaCalendar] { calendars.filter(\.allowsModifications) }

    /// De agenda "Gedaan", waar een afgevinkte afspraak heen gaat (nil als die er niet is). Staan er twee, dan die van
    /// het account van de afspraak.
    func doneCalendar(for event: AgendaEvent) -> AgendaCalendar? {
        let found = writableCalendars.filter { calendar in
            [calendar.title, calendar.originalTitle].contains { $0.caseInsensitiveCompare("Gedaan") == .orderedSame }
        }
        guard found.count > 1 else { return found.first }
        let account = store.calendar(withIdentifier: event.calendarID)?.source?.sourceIdentifier
        return found.first { store.calendar(withIdentifier: $0.id)?.source?.sourceIdentifier == account } ?? found.first
    }

    /// Standaard doelagenda: de ingestelde, anders "Werk", anders de eerste zichtbare schrijfbare.
    func defaultTargetCalendarID(hiddenCalendarIDs: Set<String>) -> String? {
        let writable = writableCalendars
        if let id = AppSettings.defaultCalendarID, writable.contains(where: { $0.id == id }) { return id }
        if let work = writable.first(where: { $0.title.lowercased() == "werk" }) { return work.id }
        if let visible = writable.first(where: { !hiddenCalendarIDs.contains($0.id) }) { return visible.id }
        return writable.first?.id
    }

    func createEvent(title: String, start: Date, end: Date, calendarID: String) throws {
        if TestMode.isOn {
            testEvents.append(TestData.event(title: title, start: start, end: end, place: nil,
                                             calendar: testCalendar(calendarID)))
            revision += 1
            return
        }
        guard let calendar = store.calendar(withIdentifier: calendarID) else {
            throw CalendarError.calendarNotFound
        }
        let event = EKEvent(eventStore: store)
        event.title = title
        event.startDate = start
        event.endDate = end
        event.calendar = calendar
        try store.save(event, span: .thisEvent)
        revision += 1
        recordCreated("Inplannen", identifier: event.eventIdentifier)
    }

    /// Zet een afspraak in een andere agenda. Bij een herhalende afspraak kiest `thisAndFuture` of alleen
    /// dit voorkomen verhuist of ook alle volgende. EventKit weigert dit soms (andere account, uitnodiging van
    /// iemand anders); die fout komt ongewijzigd terug, en niet-opgeslagen wijzigingen worden weggegooid. Geeft terug
    /// hoe je het ongedaan maakt (nil als dat niet kan).
    @discardableResult
    func moveEvent(_ event: AgendaEvent, toCalendarID: String, thisAndFuture: Bool) throws -> (@MainActor () -> Void)? {
        if TestMode.isOn {
            return testReplace(event, with: TestData.event(title: event.title, start: event.start, end: event.end,
                                                           allDay: event.isAllDay, place: event.location,
                                                           calendar: testCalendar(toCalendarID), notes: event.notes))
        }
        guard let target = store.calendar(withIdentifier: toCalendarID) else { throw CalendarError.calendarNotFound }
        guard target.allowsContentModifications else { throw CalendarError.targetReadOnly }
        guard let ek = ekEvent(for: event) else { throw CalendarError.eventNotFound }
        guard ek.calendar.allowsContentModifications else { throw CalendarError.eventReadOnly }
        let oldCalendarID = ek.calendar.calendarIdentifier
        let moved: EKEvent
        do {
            moved = try place(ek, in: target, thisAndFuture: thisAndFuture)
            try store.save(moved, span: thisAndFuture ? .futureEvents : .thisEvent, commit: false)
            try store.commit()
        } catch {
            store.reset()
            throw error
        }
        revision += 1
        guard !thisAndFuture, let identifier = moved.eventIdentifier else { return nil }
        let undo: @MainActor () -> Void = { [weak self] in self?.moveBack(identifier: identifier, toCalendarID: oldCalendarID) }
        UndoCenter.shared.record("Andere agenda kiezen", undo: undo)
        return undo
    }

    /// De afspraak om in `target` op te slaan. EventKit neemt bij een andere agenda altijd de hele reeks mee, ook bij
    /// één keer en ook als die keer al eerder los is verschoven. Daarom gaat één keer als losse afspraak mee (zonder
    /// deelnemers, die kan EventKit niet zetten) en verdwijnt hij uit de reeks; voor deze en alle volgende wordt de
    /// reeks eerst gesplitst. De aanroeper slaat op en legt vast (of zet alles terug met `store.reset()`).
    private func place(_ ek: EKEvent, in target: EKCalendar, thisAndFuture: Bool) throws -> EKEvent {
        if thisAndFuture {
            // Een wijziging splitst de reeks; daarna staat de notitie er weer zoals hij was.
            let notes = ek.notes
            ek.notes = (notes ?? "") + " "
            try store.save(ek, span: .futureEvents, commit: false)
            ek.notes = notes
        } else if ek.hasRecurrenceRules || ek.isDetached {
            let single = EKEvent(eventStore: store)
            single.calendar = target
            single.title = ek.title
            single.isAllDay = ek.isAllDay
            single.timeZone = ek.timeZone
            single.startDate = ek.startDate
            single.endDate = ek.endDate
            single.location = ek.location
            single.notes = ek.notes
            single.url = ek.url
            single.availability = ek.availability
            // Nieuwe herinneringen (en hierboven alleen de tekst van de plek): geef je die van de reeks door, dan raakt
            // de hele reeks ze kwijt.
            single.alarms = ek.alarms?.map { alarm in
                alarm.absoluteDate.map { EKAlarm(absoluteDate: $0) } ?? EKAlarm(relativeOffset: alarm.relativeOffset)
            }
            try store.remove(ek, span: .thisEvent, commit: false)
            return single
        }
        ek.calendar = target
        return ek
    }

    /// Andere begin- en eindtijd (een afspraak verslepen in de agenda). Bij een herhalende afspraak kiest
    /// `thisAndFuture` of alleen dit voorkomen verschuift of ook alle volgende. Geeft terug hoe je het ongedaan maakt
    /// (nil als dat niet kan).
    @discardableResult
    func reschedule(_ event: AgendaEvent, start: Date, end: Date, thisAndFuture: Bool) throws -> (@MainActor () -> Void)? {
        guard end > start else { throw CalendarError.invalidRange }
        if TestMode.isOn {
            return testReplace(event, with: TestData.event(title: event.title, start: start, end: end,
                                                           allDay: event.isAllDay, place: event.location,
                                                           calendar: testCalendar(event.calendarID), notes: event.notes))
        }
        guard let ek = ekEvent(for: event) else { throw CalendarError.eventNotFound }
        guard ek.calendar.allowsContentModifications else { throw CalendarError.eventReadOnly }
        let oldStart: Date = ek.startDate
        let oldEnd: Date = ek.endDate
        let undoable = !thisAndFuture && !ek.hasRecurrenceRules
        ek.startDate = start
        ek.endDate = end
        do {
            try store.save(ek, span: thisAndFuture ? .futureEvents : .thisEvent)
        } catch {
            store.reset()
            throw error
        }
        revision += 1
        guard undoable, let identifier = ek.eventIdentifier else { return nil }
        let undo: @MainActor () -> Void = { [weak self] in self?.setTimes(identifier: identifier, start: oldStart, end: oldEnd) }
        UndoCenter.shared.record("Afspraak verschuiven", undo: undo, redo: { [weak self] in
            self?.setTimes(identifier: identifier, start: start, end: end)
        })
        return undo
    }

    // MARK: Ongedaan maken (alleen afspraken die niet herhalen)

    private func setTimes(identifier: String, start: Date, end: Date) {
        guard let ek = store.event(withIdentifier: identifier), ek.calendar.allowsContentModifications else { return }
        ek.startDate = start
        ek.endDate = end
        do {
            try store.save(ek, span: .thisEvent)
            revision += 1
        } catch {
            store.reset()
        }
    }

    private func removeEvent(identifier: String) {
        guard let ek = store.event(withIdentifier: identifier), ek.calendar.allowsContentModifications else { return }
        do {
            try store.remove(ek, span: .thisEvent)
            revision += 1
        } catch {
            store.reset()
        }
    }

    private func moveBack(identifier: String, toCalendarID calendarID: String) {
        guard let ek = store.event(withIdentifier: identifier), let target = store.calendar(withIdentifier: calendarID),
              target.allowsContentModifications else { return }
        ek.calendar = target
        do {
            try store.save(ek, span: .thisEvent)
            revision += 1
        } catch {
            store.reset()
        }
    }

    private func recordCreated(_ name: String, identifier: String?) {
        guard let identifier else { return }
        UndoCenter.shared.record(name, undo: { [weak self] in self?.removeEvent(identifier: identifier) })
    }

    // MARK: Kleuren

    /// Stelt een eigen kleur in voor een agenda (alleen in Werkbank; de Agenda-app en de agenda zelf blijven ongemoeid).
    /// `nil` zet de oorspronkelijke kleur terug.
    func setColor(_ color: Color?, forCalendar id: String) {
        CalendarColors.set(color, for: id)
        reloadCalendars()
        revision += 1
    }

    /// Eigen naam voor een agenda, alleen in Werkbank; leeg zet de naam van de agenda zelf terug.
    func rename(calendar id: String, to name: String) {
        CalendarNames.set(name, for: id)
        reloadCalendars()
        revision += 1
    }

    var hasCustomColors: Bool { CalendarColors.hasAny }
    func hasCustomColor(_ id: String) -> Bool { CalendarColors.color(for: id) != nil }

    // MARK: Bewerken

    /// De bewerkbare velden van een afspraak, zoals ze nu in EventKit staan.
    func editableEvent(for event: AgendaEvent) -> EventEdit? {
        if TestMode.isOn {
            return EventEdit(title: event.title, location: event.location ?? "", urlText: "", isAllDay: event.isAllDay,
                             start: event.start, end: event.end, calendarID: event.calendarID, repeatOption: .none,
                             alert: .none, availability: .busy, notes: event.notes ?? "", canModify: true)
        }
        guard let ek = ekEvent(for: event) else { return nil }
        let rules = ek.recurrenceRules ?? []
        let repeatOption: EventRepeat
        if rules.isEmpty {
            repeatOption = .none
        } else if rules.count == 1, let rule = rules.first, rule.recurrenceEnd == nil,
                  rule.daysOfTheWeek == nil, rule.daysOfTheMonth == nil, rule.monthsOfTheYear == nil,
                  rule.weeksOfTheYear == nil, rule.daysOfTheYear == nil, rule.setPositions == nil {
            switch (rule.frequency, rule.interval) {
            case (.daily, 1): repeatOption = .daily
            case (.weekly, 1): repeatOption = .weekly
            case (.weekly, 2): repeatOption = .biweekly
            case (.monthly, 1): repeatOption = .monthly
            case (.yearly, 1): repeatOption = .yearly
            default: repeatOption = .custom
            }
        } else {
            repeatOption = .custom
        }
        let alarms = ek.alarms ?? []
        let alert: EventAlert
        if alarms.isEmpty {
            alert = .none
        } else if alarms.count == 1, alarms[0].absoluteDate == nil, alarms[0].proximity == .none,
                  let match = EventAlert(rawValue: Int((-alarms[0].relativeOffset / 60).rounded())), match.rawValue >= 0 {
            alert = match
        } else {
            alert = .custom
        }
        let availability: EventAvailability = switch ek.availability {
        case .free: .free
        case .tentative: .tentative
        case .unavailable: .unavailable
        default: .busy
        }
        return EventEdit(title: ek.title ?? "", location: ek.location ?? "", urlText: ek.url?.absoluteString ?? "",
                         isAllDay: ek.isAllDay, start: ek.startDate, end: ek.endDate,
                         calendarID: ek.calendar.calendarIdentifier, repeatOption: repeatOption, alert: alert,
                         availability: availability, notes: ek.notes ?? "",
                         canModify: ek.calendar.allowsContentModifications)
    }

    func saveEvent(_ event: AgendaEvent, edit: EventEdit, original: EventEdit, thisAndFuture: Bool) throws {
        if TestMode.isOn {
            testReplace(event, with: testEvent(edit))
            return
        }
        guard var ek = ekEvent(for: event) else { throw CalendarError.eventNotFound }
        guard ek.calendar.allowsContentModifications else { throw CalendarError.eventReadOnly }
        let undoable = !thisAndFuture && original.repeatOption == .none && edit.repeatOption == .none
        do {
            if edit.calendarID != ek.calendar.calendarIdentifier {
                guard let target = store.calendar(withIdentifier: edit.calendarID) else { throw CalendarError.calendarNotFound }
                guard target.allowsContentModifications else { throw CalendarError.targetReadOnly }
                ek = try place(ek, in: target, thisAndFuture: thisAndFuture)
            }
            try apply(edit, to: ek, originalRepeat: original.repeatOption, originalAlert: original.alert)
            try store.save(ek, span: thisAndFuture ? .futureEvents : .thisEvent, commit: false)
            try store.commit()
        } catch {
            store.reset()
            throw error
        }
        revision += 1
        if undoable, let identifier = ek.eventIdentifier {
            UndoCenter.shared.record("Afspraak wijzigen", undo: { [weak self] in
                self?.restore(identifier: identifier, to: original, from: edit)
            })
        }
    }

    private func restore(identifier: String, to original: EventEdit, from current: EventEdit) {
        guard let ek = store.event(withIdentifier: identifier), ek.calendar.allowsContentModifications else { return }
        if original.calendarID != ek.calendar.calendarIdentifier,
           let calendar = store.calendar(withIdentifier: original.calendarID), calendar.allowsContentModifications {
            ek.calendar = calendar
        }
        do {
            try apply(original, to: ek, originalRepeat: current.repeatOption, originalAlert: current.alert)
            try store.save(ek, span: .thisEvent)
            revision += 1
        } catch {
            store.reset()
        }
    }

    /// Maakt een nieuwe afspraak met alle velden van het bewerkformulier.
    func createEvent(edit: EventEdit) throws {
        if TestMode.isOn {
            testEvents.append(testEvent(edit))
            revision += 1
            return
        }
        let identifier = try insert(edit: edit)
        recordCreated("Afspraak maken", identifier: identifier)
    }

    @discardableResult
    private func insert(edit: EventEdit) throws -> String? {
        guard let calendar = store.calendar(withIdentifier: edit.calendarID) else { throw CalendarError.calendarNotFound }
        guard calendar.allowsContentModifications else { throw CalendarError.targetReadOnly }
        let ek = EKEvent(eventStore: store)
        ek.calendar = calendar
        try apply(edit, to: ek, originalRepeat: nil, originalAlert: nil)
        do {
            try store.save(ek, span: .thisEvent)
        } catch {
            store.reset()
            throw error
        }
        revision += 1
        return ek.eventIdentifier
    }

    /// Zet de velden van het formulier op een EKEvent. Herhaling en herinnering worden alleen aangeraakt als ze
    /// anders zijn dan voor het bewerken (zo blijft een aangepaste regel staan).
    private func apply(_ edit: EventEdit, to ek: EKEvent, originalRepeat: EventRepeat?, originalAlert: EventAlert?) throws {
        let cal = Calendar.current
        var start = edit.start
        var end = edit.end
        if edit.isAllDay {
            start = cal.startOfDay(for: edit.start)
            end = cal.date(byAdding: DateComponents(day: 1, second: -1), to: cal.startOfDay(for: edit.end)) ?? edit.end
            guard end >= start else { throw CalendarError.invalidRange }
        } else {
            guard end > start else { throw CalendarError.invalidRange }
        }

        let urlText = edit.urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        var url: URL?
        if !urlText.isEmpty {
            guard let parsed = URL(string: urlText), parsed.scheme != nil else { throw CalendarError.invalidURL }
            url = parsed
        }

        let title = edit.title.trimmingCharacters(in: .whitespacesAndNewlines)
        ek.title = title.isEmpty ? "(zonder titel)" : title
        ek.location = edit.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : edit.location
        ek.url = url
        ek.isAllDay = edit.isAllDay
        ek.startDate = start
        ek.endDate = end
        ek.notes = edit.notes.isEmpty ? nil : edit.notes
        ek.availability = switch edit.availability {
        case .busy: .busy
        case .free: .free
        case .tentative: .tentative
        case .unavailable: .unavailable
        }

        if edit.repeatOption != .custom, edit.repeatOption != (originalRepeat ?? .none) {
            for rule in ek.recurrenceRules ?? [] { ek.removeRecurrenceRule(rule) }
            if let rule = edit.repeatOption.rule { ek.addRecurrenceRule(rule) }
        }
        if edit.alert != .custom, edit.alert != (originalAlert ?? .none) {
            for alarm in ek.alarms ?? [] { ek.removeAlarm(alarm) }
            if edit.alert != .none { ek.addAlarm(EKAlarm(relativeOffset: -Double(edit.alert.rawValue) * 60)) }
        }
    }

    /// Lege afspraak voor het formulier "nieuwe afspraak" (standaardagenda, bezet, geen herhaling).
    func blankEdit(start: Date, end: Date, hiddenCalendarIDs: Set<String>) -> EventEdit {
        EventEdit(title: "", location: "", urlText: "", isAllDay: false, start: start, end: end,
                  calendarID: defaultTargetCalendarID(hiddenCalendarIDs: hiddenCalendarIDs) ?? "",
                  repeatOption: .none, alert: .none, availability: .busy, notes: "", canModify: true)
    }

    func deleteEvent(_ event: AgendaEvent, thisAndFuture: Bool) throws {
        if TestMode.isOn {
            testReplace(event, with: nil)
            return
        }
        guard let ek = ekEvent(for: event) else { throw CalendarError.eventNotFound }
        guard ek.calendar.allowsContentModifications else { throw CalendarError.eventReadOnly }
        // Voor ⌘Z: de velden van een losse afspraak (deelnemers kunnen niet terug).
        let snapshot = ek.hasRecurrenceRules ? nil : editableEvent(for: event)
        do {
            try store.remove(ek, span: thisAndFuture ? .futureEvents : .thisEvent)
        } catch {
            store.reset()
            throw error
        }
        revision += 1
        if let snapshot {
            UndoCenter.shared.record("Afspraak verwijderen", undo: { [weak self] in _ = try? self?.insert(edit: snapshot) })
        }
    }

    private func ekEvent(for event: AgendaEvent) -> EKEvent? {
        guard !event.eventIdentifier.isEmpty else { return nil }
        let predicate = store.predicateForEvents(withStart: event.start.addingTimeInterval(-1),
                                                 end: event.end.addingTimeInterval(1), calendars: nil)
        return store.events(matching: predicate).first {
            $0.eventIdentifier == event.eventIdentifier && $0.startDate == event.start
        }
    }

    enum CalendarError: LocalizedError {
        case calendarNotFound, targetReadOnly, eventNotFound, eventReadOnly, invalidRange, invalidURL
        var errorDescription: String? {
            switch self {
            case .calendarNotFound: "De gekozen agenda bestaat niet meer."
            case .targetReadOnly: "In die agenda kun je niets toevoegen (alleen lezen)."
            case .eventNotFound: "De afspraak is niet meer gevonden; hij is waarschijnlijk gewijzigd."
            case .eventReadOnly: "Deze afspraak staat in een agenda die je niet kunt wijzigen."
            case .invalidRange: "Het einde moet na het begin liggen."
            case .invalidURL: "Die link is geen geldige URL (bijvoorbeeld https://…)."
            }
        }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

// MARK: - Bewerken: waarden

enum EventRepeat: String, CaseIterable, Identifiable {
    case none, daily, weekly, biweekly, monthly, yearly, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "Nooit"
        case .daily: "Elke dag"
        case .weekly: "Elke week"
        case .biweekly: "Elke 2 weken"
        case .monthly: "Elke maand"
        case .yearly: "Elk jaar"
        case .custom: "Aangepast (ongewijzigd)"
        }
    }
    var rule: EKRecurrenceRule? {
        switch self {
        case .none, .custom: nil
        case .daily: EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil)
        case .weekly: EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil)
        case .biweekly: EKRecurrenceRule(recurrenceWith: .weekly, interval: 2, end: nil)
        case .monthly: EKRecurrenceRule(recurrenceWith: .monthly, interval: 1, end: nil)
        case .yearly: EKRecurrenceRule(recurrenceWith: .yearly, interval: 1, end: nil)
        }
    }
}

/// Herinnering: het aantal minuten vóór de afspraak (-1 = geen, -2 = een aangepaste die ongewijzigd blijft).
enum EventAlert: Int, CaseIterable, Identifiable {
    case none = -1, custom = -2
    case atTime = 0, min5 = 5, min10 = 10, min15 = 15, min30 = 30, hour1 = 60, hour2 = 120, day1 = 1440, day2 = 2880
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .none: "Geen"
        case .custom: "Aangepast (ongewijzigd)"
        case .atTime: "Op het moment zelf"
        case .min5: "5 minuten ervoor"
        case .min10: "10 minuten ervoor"
        case .min15: "15 minuten ervoor"
        case .min30: "30 minuten ervoor"
        case .hour1: "1 uur ervoor"
        case .hour2: "2 uur ervoor"
        case .day1: "1 dag ervoor"
        case .day2: "2 dagen ervoor"
        }
    }
}

enum EventAvailability: CaseIterable, Identifiable {
    case busy, free, tentative, unavailable
    var id: Self { self }
    var title: String {
        switch self {
        case .busy: "Bezet"
        case .free: "Beschikbaar"
        case .tentative: "Voorlopig"
        case .unavailable: "Niet aanwezig"
        }
    }
}

struct EventEdit: Equatable {
    var title: String
    var location: String
    var urlText: String
    var isAllDay: Bool
    var start: Date
    var end: Date
    var calendarID: String
    var repeatOption: EventRepeat
    var alert: EventAlert
    var availability: EventAvailability
    var notes: String
    var canModify: Bool
}

// MARK: - Eigen agendanamen

/// Eigen naam per agenda, alleen binnen Werkbank (UserDefaults). Niet naar de iPhone: agenda-id's verschillen per toestel.
enum CalendarNames {
    static let key = "calendar.names"

    static func name(for id: String) -> String? {
        let name = (UserDefaults.standard.dictionary(forKey: key) as? [String: String])?[id]
        return name?.isEmpty == false ? name : nil
    }

    static func set(_ name: String, for id: String) {
        var all = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        all[id] = trimmed.isEmpty ? nil : trimmed
        UserDefaults.standard.set(all, forKey: key)
    }
}

// MARK: - Eigen agendakleuren

/// Eigen kleur per agenda, alleen binnen Werkbank (UserDefaults). EventKit kent geen kleur per afspraak.
@MainActor
enum CalendarColors {
    private static let key = "calendar.colors"

    /// Eén keer uit UserDefaults gelezen, daarna uit het geheugen (wordt per afspraak opgevraagd).
    private static var cache: [String: [Double]]?

    private static var stored: [String: [Double]] {
        if let cache { return cache }
        let loaded = UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]] ?? [:]
        cache = loaded
        return loaded
    }

    static var hasAny: Bool { !stored.isEmpty }

    /// Opnieuw uit UserDefaults lezen (na het overnemen van voorkeuren van een andere Mac).
    static func reload() { cache = nil }

    static func color(for id: String) -> Color? {
        guard let c = stored[id], c.count == 3 else { return nil }
        return Color(.sRGB, red: c[0], green: c[1], blue: c[2], opacity: 1)
    }

    static func set(_ color: Color?, for id: String) {
        var all = stored
        if let color, let components = rgb(color) { all[id] = components } else { all[id] = nil }
        UserDefaults.standard.set(all, forKey: key)
        cache = all
    }

    private static func rgb(_ color: Color) -> [Double]? {
        #if os(macOS)
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        return [Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent)]
        #else
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        return [Double(r), Double(g), Double(b)]
        #endif
    }
}
