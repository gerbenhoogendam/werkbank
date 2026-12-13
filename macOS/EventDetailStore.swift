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

    func present(_ target: EventTarget, day: Date) {
        presented = Presented(day: day, target: target)
        preview = nil
    }

    func close() {
        presented = nil
        preview = nil
    }
}
