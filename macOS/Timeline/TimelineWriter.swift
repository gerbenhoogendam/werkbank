import SwiftData
import SwiftUI
import WerkbankCore

/// Voorstellen van de tijdlijn naar Tijd schrijven, als afgeronde regels (zoals Dag afsluiten). ⌘Z haalt ze er samen
/// weer uit.
@MainActor
enum TimelineWriter {
    @discardableResult
    static func write(_ proposals: [TimelineProposal], context: ModelContext) -> Int {
        var snapshots: [TimeEntrySnapshot] = []
        for proposal in proposals where proposal.seconds > 0 {
            let entry = TimeEntry(title: proposal.what, client: TimerService.normalized(proposal.client), source: .support)
            // De dag van het werk (gisteren), niet het moment van schrijven: die datum gaat naar de boekhouding.
            entry.createdAt = proposal.start
            entry.accumulated = proposal.seconds
            entry.firstStart = proposal.start
            entry.lastStart = proposal.start
            entry.finishedAt = proposal.end
            entry.status = .finished
            context.insert(entry)
            snapshots.append(TimeEntrySnapshot(entry))
        }
        TimerService.save(context)
        guard !snapshots.isEmpty else { return 0 }
        UndoCenter.shared.record("Voorstellen schrijven", undo: {
            for snapshot in snapshots {
                if let entry = TimerService.entry(withID: snapshot.id, in: context) { context.delete(entry) }
            }
            TimerService.save(context)
        }, redo: {
            for snapshot in snapshots { snapshot.recreate(in: context) }
            TimerService.save(context)
        })
        return snapshots.count
    }

    /// Overslaan: komt niet meer terug (⌘Z wel).
    static func skip(_ proposals: [TimelineProposal], on date: Date) {
        let ids = proposals.map(\.id)
        guard !ids.isEmpty else { return }
        TimelineStore.shared.skip(ids, on: date)
        UndoCenter.shared.record("Voorstel overslaan", undo: { TimelineStore.shared.unskip(ids, on: date) },
                                 redo: { TimelineStore.shared.skip(ids, on: date) })
    }

    static func message(written count: Int) -> String {
        count == 1 ? "1 tijdregel toegevoegd" : "\(count) tijdregels toegevoegd"
    }
}

extension TimelineProposal {
    func contains(_ time: Date) -> Bool { start <= time && time < end }

    /// Een kaart bovenaan de tijdlijn (dubbelklik): de hele sessie, met de naam als omschrijving.
    init(card: TimelineCard) {
        self.init(id: "kaart-\(Int(card.start.timeIntervalSince1970))", client: card.client ?? "", start: card.start,
                  end: card.end, seconds: card.end.timeIntervalSince(card.start), what: card.name)
    }
}

/// De blauwe ronde handeling met een vinkje: schrijven.
struct TimelineWriteButton: View {
    var help = "Schrijven"
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "checkmark")
                .font(.werk(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(ABLook.blue))
                .shadow(color: ABLook.blue.opacity(0.35), radius: 6, y: 4)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}
