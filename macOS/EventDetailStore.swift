import Foundation
import Observation

/// Wat het detailvenster in de dagkolom toont.
enum EventTarget: Equatable {
    case existing(AgendaEvent)
    case new(start: Date, end: Date)
}

/// Welke afspraak (of nieuwe afspraak) er nu in welke dagkolom van de agenda is opgeklapt.
@MainActor
@Observable
final class EventDetailStore {
    static let shared = EventDetailStore()

    struct Presented: Equatable {
        var day: Date
        var target: EventTarget
        var id = UUID()
    }

    /// De dag waar de afspraak in de editor naartoe gaat (naast de editor), zolang je datum of tijd instelt.
    struct DayPreview: Equatable {
        var start: Date
        var end: Date
        var title: String
        /// De afspraak zelf (bij bewerken), die niet nog eens tussen de andere staat.
        var excludeID: String?
    }

    private(set) var presented: Presented?
    var preview: DayPreview?
    /// Met de knop Vergroten in de agendakop: de agenda over het board en Tijd schrijven, ook zonder open afspraak.
    var enlarged = false
    /// Vergroot: alleen met de knop. Een open afspraak staat in de gewone agenda, over drie dagkolommen.
    var isExpanded: Bool { enlarged }

    private init() {
        // Testmodus: `-eventEditorNew YES` opent bij het starten een nieuwe afspraak, vandaag 10:00–11:00, in de
        // vergrote agenda (dan past de editor).
        if TestMode.isOn, UserDefaults.standard.bool(forKey: "eventEditorNew") {
            enlarged = true
            let day = Calendar.current.startOfDay(for: Date())
            present(.new(start: day.addingTimeInterval(10 * 3600), end: day.addingTimeInterval(11 * 3600)), day: day)
        }
    }

    func present(_ target: EventTarget, day: Date) {
        presented = Presented(day: day, target: target)
        preview = nil
    }

    /// Wanneer de editor voor het laatst sloot (zie `justClosed`).
    private(set) var closedAt = Date.distantPast
    /// De editor sloot net: de klik die hem sloot kan nog bij wat eronder ligt aankomen (de tijdlijn).
    var justClosed: Bool { Date().timeIntervalSince(closedAt) < 0.4 }

    func close() {
        if presented != nil { closedAt = Date() }
        presented = nil
        preview = nil
    }
}
