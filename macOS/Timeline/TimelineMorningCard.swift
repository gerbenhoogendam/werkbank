import SwiftData
import SwiftUI
import WerkbankCore

/// Bovenaan Tijd schrijven (bord Ochtend van het ontwerp "Werkbank tijdlijn"): wat de tijdlijn op de vorige werkdag zag
/// en nog niet geschreven is. Aanvinken, de blauwe knop schrijft de aangevinkte en slaat de rest over; daarna is de
/// kaart weg.
struct TimelineMorningCard: View {
    /// Verandert als er tijdregels bij komen of weggaan (ook met ⌘Z): dan opnieuw rekenen.
    let trigger: Int
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    @State private var day: Date?
    @State private var proposals: [TimelineProposal] = []
    @State private var off: Set<String> = []
    private let store = TimelineStore.shared

    var body: some View {
        VStack(spacing: 0) {
            if let day, !proposals.isEmpty { card(day) }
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
        // De vorige dag waarop de tijdlijn iets zag (na het weekend de vrijdag), hooguit een week terug.
        for back in 1...7 {
            guard let date = calendar.date(byAdding: .day, value: -back, to: today) else { continue }
            let recorded = store.day(date)
            guard !recorded.windows.isEmpty || !recorded.teamViewer.isEmpty || !recorded.calls.isEmpty else { continue }
            let found = TimelineModel.build(day: recorded, date: date, context: context, revision: 0).proposals
            day = date
            proposals = found
            off.formIntersection(found.map(\.id))
            return
        }
        day = nil
        proposals = []
    }

    private func card(_ day: Date) -> some View {
        let chosen = proposals.filter { !off.contains($0.id) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                ABLabel(Self.title(day))
                Spacer()
                Text(hours(proposals))
                    .font(.werk(size: 24, weight: .bold))
                    .tracking(-0.6)
                    .foregroundStyle(Color.fieldLabel)
            }
            .padding(.horizontal, 4)
            VStack(spacing: 2) {
                ForEach(proposals) { proposal in row(proposal) }
            }
            HStack(spacing: 8) {
                ABGlassButton(title: "Tijdlijn", leading: "calendar.day.timeline.left") { WindowRouter.showTimeline(on: day) }
                Spacer()
                Text(hours(chosen))
                    .font(.werk(size: 13, weight: .semibold))
                    .foregroundStyle(ThingsColor.textSecondary)
                TimelineWriteButton(help: "Aangevinkte schrijven") { write(day) }
            }
            .padding(.horizontal, 2)
        }
        .padding(EdgeInsets(top: 16, leading: 14, bottom: 14, trailing: 14))
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(ThingsColor.cardBackground)
                .shadow(color: ThingsColor.accent.opacity(0.10), radius: 10, y: 6)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(ThingsColor.accent.opacity(0.45), lineWidth: 1.5)
        }
    }

    private func row(_ proposal: TimelineProposal) -> some View {
        let tint = TimelineTint.colors(proposal.client)
        let on = !off.contains(proposal.id)
        return Button {
            if on { off.insert(proposal.id) } else { off.remove(proposal.id) }
        } label: {
            HStack(spacing: 10) {
                Text(String(proposal.client.prefix(1)))
                    .font(.werk(size: 12, weight: .bold))
                    .foregroundStyle(tint.fg)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(tint.bg))
                VStack(alignment: .leading, spacing: 1) {
                    Text(proposal.client)
                        .font(.werk(size: 14, weight: .semibold))
                        .foregroundStyle(ThingsColor.textPrimary)
                    Text(proposal.what)
                        .font(.werk(size: 12))
                        .foregroundStyle(ThingsColor.textSecondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Text(hours([proposal]))
                    .font(.werk(size: 14, weight: .semibold))
                    .foregroundStyle(ThingsColor.textPrimary)
                ZStack {
                    if on {
                        Circle().fill(ThingsColor.accent).shadow(color: ThingsColor.accent.opacity(0.35), radius: 3, y: 2)
                        Image(systemName: "checkmark").font(.werk(size: 11, weight: .heavy)).foregroundStyle(.white)
                    } else {
                        Circle().fill(ThingsColor.cardBackground)
                        Circle().strokeBorder(ThingsColor.textPrimary.opacity(0.18), lineWidth: 1.5)
                    }
                }
                .frame(width: 24, height: 24)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(TimelineFormat.range(proposal.start, proposal.end))
    }

    private func write(_ day: Date) {
        let chosen = proposals.filter { !off.contains($0.id) }
        let count = TimelineWriter.write(chosen, context: context)
        // Wat niet aangevinkt was: overgeslagen, dan is de kaart klaar.
        TimelineWriter.skip(proposals.filter { off.contains($0.id) }, on: day)
        appState.announce(count > 0 ? TimelineWriter.message(written: count) : "Voorstellen overgeslagen")
        off = []
        load()
    }

    private func hours(_ list: [TimelineProposal]) -> String {
        Billing.formatHours(list.reduce(0) { $0 + TimelineModel.hours($1) }) + " u"
    }

    private static let short: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "nl_NL")
        formatter.dateFormat = "EEE d MMM"
        return formatter
    }()

    /// "Gisteren · di 15 dec", anders "Vr 12 dec".
    static func title(_ day: Date) -> String {
        let text = short.string(from: day).replacingOccurrences(of: ".", with: "")
        if Calendar.current.isDateInYesterday(day) { return "Gisteren · " + text }
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
