import SwiftData
import SwiftUI
import WerkbankCore

/// Bovenaan Tijd schrijven (bord Ochtend van het ontwerp "Werkbank tijdlijn"): wat de tijdlijn de afgelopen week zag
/// en nog niet geschreven is, per dag ("Suggestie tijd 17 december") om open te klappen. Per regel schrijven (✓) of
/// afwijzen (×); de details staan in de tijdlijn (Naar Tijdlijn). Tekstmaten als de kaarten in de kolommen.
struct TimelineMorningCard: View {
    /// Verandert als er tijdregels bij komen of weggaan (ook met ⌘Z): dan opnieuw rekenen.
    let trigger: Int
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    @State private var days: [(date: Date, proposals: [TimelineProposal])] = []
    @State private var open: Set<Date> = []
    private let store = TimelineStore.shared

    var body: some View {
        VStack(spacing: 0) {
            if !days.isEmpty { card }
        }
        .onAppear(perform: load)
        .onChange(of: trigger) { load() }
        .onChange(of: store.skipped) { load() }
        // Klanten raden met het adresboek: pas als dat geladen is.
        .onChange(of: AddressBookStore.shared.version) { load() }
    }

    private func load() {
        guard !Klantversie.aan else { return }
        AddressBookStore.shared.loadIfNeeded()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        // Elke dag van de afgelopen week waarop de tijdlijn iets zag dat nog niet geschreven of afgewezen is.
        days = (1...7).compactMap { back in
            guard let date = calendar.date(byAdding: .day, value: -back, to: today) else { return nil }
            let recorded = store.day(date)
            guard !recorded.windows.isEmpty || !recorded.teamViewer.isEmpty || !recorded.calls.isEmpty else { return nil }
            let found = TimelineModel.build(day: recorded, date: date, context: context, revision: 0).proposals
            return found.isEmpty ? nil : (date, found)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(days, id: \.date) { day in
                section(day.date, day.proposals)
            }
        }
        .padding(8)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ThingsColor.cardBackground)
                .shadow(color: ThingsColor.accent.opacity(0.10), radius: 10, y: 6)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(ThingsColor.accent.opacity(0.45), lineWidth: 1.5)
        }
    }

    private func section(_ day: Date, _ proposals: [TimelineProposal]) -> some View {
        let isOpen = open.contains(day)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    if isOpen { open.remove(day) } else { open.insert(day) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(Self.title(day))
                        .cardFont(.title)
                        .foregroundStyle(Color.fieldLabel)
                    Spacer(minLength: 0)
                    Text(hours(proposals))
                        .cardFont(.meta)
                        .monospacedDigit()
                        .foregroundStyle(ThingsColor.textSecondary)
                    Image(systemName: "chevron.right")
                        .font(.werk(size: 10, weight: .semibold))
                        .foregroundStyle(ThingsColor.textSecondary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .frame(width: 14)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOpen ? .isSelected : [])
            if isOpen {
                VStack(spacing: 0) {
                    ForEach(proposals) { proposal in row(proposal, on: day) }
                }
                HStack {
                    Spacer()
                    ABGlassButton(title: "Naar Tijdlijn", leading: "calendar.day.timeline.left") {
                        WindowRouter.showTimeline(on: day)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.top, 4)
                .padding(.bottom, 6)
            }
        }
    }

    private func row(_ proposal: TimelineProposal, on day: Date) -> some View {
        let tint = TimelineTint.colors(proposal.client)
        return HStack(spacing: 8) {
            Text(String(proposal.client.prefix(1)))
                .font(.werk(size: 10, weight: .bold))
                .foregroundStyle(tint.fg)
                .frame(width: 22, height: 22)
                .background(Circle().fill(tint.bg))
            VStack(alignment: .leading, spacing: 1) {
                Text(proposal.client)
                    .cardFont(.title)
                    .foregroundStyle(ThingsColor.textPrimary)
                if !proposal.what.isEmpty {
                    Text(proposal.what)
                        .cardFont(.meta)
                        .foregroundStyle(ThingsColor.textSecondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Text(hours([proposal]))
                .cardFont(.meta)
                .monospacedDigit()
                .foregroundStyle(ThingsColor.textPrimary)
            roundButton("xmark", help: "Afwijzen", tint: nil) {
                TimelineWriter.skip([proposal], on: day)
                appState.announce("Voorstel afgewezen")
            }
            roundButton("checkmark", help: "Schrijven", tint: ThingsColor.accent) {
                let count = TimelineWriter.write([proposal], context: context)
                appState.announce(TimelineWriter.message(written: count))
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .help(TimelineFormat.range(proposal.start, proposal.end))
    }

    /// Een rond glazen knopje: afwijzen (wit glas) of schrijven (oranje glas).
    private func roundButton(_ symbol: String, help: String, tint: Color?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.werk(size: 9, weight: .bold))
                .foregroundStyle(tint == nil ? ThingsColor.textSecondary : ThingsColor.onAccent)
                .frame(width: 22, height: 22)
                .background { GlasSheen(shape: Circle(), raised: tint != nil, tint: tint, interactive: true) }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private func hours(_ list: [TimelineProposal]) -> String {
        Billing.formatHours(list.reduce(0) { $0 + TimelineModel.hours($1) }) + " u"
    }

    private static let long: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "nl_NL")
        formatter.dateFormat = "d MMMM"
        return formatter
    }()

    /// "Suggestie tijd 17 december".
    static func title(_ day: Date) -> String { "Suggestie tijd " + long.string(from: day) }
}
