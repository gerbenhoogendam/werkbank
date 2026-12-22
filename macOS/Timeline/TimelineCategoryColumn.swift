import SwiftUI
import WerkbankCore

/// Eén regel in de kolom van een categorie: een blok (van–tot) of een moment (gekopieerd).
struct TimelineCategoryItem: Identifiable {
    let id: Int
    let start: Date
    let end: Date?
    let title: String
    let detail: String
    /// De kleur van de stip: zoals op de baan (een venster in de kleur van zijn app, de rest in die van de klant).
    let tint: TimelineTint
    var proposal = false

    func contains(_ time: Date) -> Bool {
        guard let end else { return abs(time.timeIntervalSince(start)) < 60 }
        return start <= time && time < end
    }

    /// De regels van een baan, van vroeg naar laat. Vensters korter dan een minuut niet: Appgebruik meet om de vijf
    /// seconden en zou anders honderden regels krijgen.
    @MainActor static func items(_ lane: TimelineLane, _ model: TimelineModel) -> [TimelineCategoryItem] {
        func blocks(_ list: [TimelineBlock], title: (TimelineBlock) -> String, detail: (TimelineBlock) -> String)
            -> [(Date, Date?, String, String, TimelineTint, Bool)] {
            list.map { ($0.start, $0.end, title($0), detail($0), $0.tint, false) }
        }
        func duration(_ block: TimelineBlock) -> String { TimelineFormat.duration(block.end.timeIntervalSince(block.start)) }
        func windowLines(_ list: [TimelineBlock]) -> [(Date, Date?, String, String, TimelineTint, Bool)] {
            blocks(list.filter { $0.away || $0.end.timeIntervalSince($0.start) >= 60 }, title: { block in
                block.away ? block.label : block.title.isEmpty ? block.app : block.title
            }, detail: { block in
                block.away ? duration(block)
                    : [block.title.isEmpty ? nil : block.app, duration(block),
                       block.inputDuration > 0 ? "invoer " + TimelineFormat.duration(block.inputDuration) : nil]
                    .compactMap { $0 }.joined(separator: " · ")
            })
        }
        let lines: [(Date, Date?, String, String, TimelineTint, Bool)]
        switch lane {
        case .windows: lines = windowLines(model.windows)
        case .app(let name): lines = windowLines(model.appBlocks[name] ?? [])
        case .more: lines = []
        case .teamViewer, .calls:
            lines = blocks(lane == .calls ? model.calls : model.teamViewer, title: \.label) { block in
                [duration(block), block.client.map { client in block.via.isEmpty ? client : client + " (via " + block.via + ")" }]
                    .compactMap { $0 }.joined(separator: " · ")
            }
        case .agenda: lines = blocks(model.agenda, title: \.label, detail: duration)
        case .written:
            lines = blocks(model.written, title: { $0.client ?? $0.title }, detail: { block in
                block.label + (block.detail.isEmpty ? "" : " · " + block.detail)
            }) + model.proposals.map { proposal in
                (proposal.start, proposal.end, proposal.client,
                 "Voorstel · " + Billing.formatHours(TimelineModel.hours(proposal)) + " u · " + proposal.what,
                 TimelineTint.client(proposal.client), true)
            }
        case .clips:
            lines = model.clips.enumerated().map { index, clip in
                (clip.time, nil, clip.concealed ? "•••••••• verborgen" : clip.text ?? "•••••••• niet gelezen",
                 [clip.app, clip.title].filter { !$0.isEmpty }.joined(separator: " · "),
                 model.clipTints.indices.contains(index) ? model.clipTints[index] : .none, false)
            }
        }
        return lines.sorted { $0.0 < $1.0 }.enumerated().map { index, line in
            TimelineCategoryItem(id: index, start: line.0, end: line.1, title: line.2, detail: line.3, tint: line.4,
                                 proposal: line.5)
        }
    }
}

/// Rechts naast de tijdlijn: één categorie over de hele dag (een balk) en daaronder alles met de tijden. Een regel
/// aanklikken zet het tijdstip erop.
struct TimelineCategoryColumn: View {
    let lane: TimelineLane
    let model: TimelineModel
    /// Voor het tijdstip: de kolom leest het zelf, zodat door de tijd gaan niet het hele venster opnieuw opbouwt.
    let viewport: TimelineViewport
    let onPick: (Date) -> Void
    let onClose: () -> Void
    @State private var memo = Memo()

    /// De regels van de baan, bewaard tot de dag of de baan verandert: door de tijd gaan vroeg ze anders bij elk beeld
    /// opnieuw op (op een drukke dag meer dan duizend vensters sorteren).
    @MainActor private final class Memo {
        var lane: TimelineLane?
        var revision = -1
        var items: [TimelineCategoryItem] = []

        func items(_ lane: TimelineLane, _ model: TimelineModel) -> [TimelineCategoryItem] {
            if lane != self.lane || model.revision != revision {
                items = TimelineCategoryItem.items(lane, model)
                self.lane = lane
                revision = model.revision
            }
            return items
        }
    }

    var body: some View {
        let playhead = viewport.playhead
        let items = memo.items(lane, model)
        // Wat op het tijdstip loopt (oranje vlak); anders het laatste ervoor (oranje tijd), om naartoe te scrollen.
        let running = items.last { $0.contains(playhead) }?.id
        let current = running ?? items.last { $0.start <= playhead }?.id
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lane.title)
                        .font(.werk(size: 22, weight: .bold))
                        .tracking(-0.5)
                        .foregroundStyle(ThingsColor.textPrimary)
                        .lineLimit(1)
                    Text(summary(items))
                        .font(.werk(size: 12.5))
                        .foregroundStyle(ThingsColor.textSecondary)
                }
                Spacer(minLength: 8)
                ABRoundButton(systemImage: "xmark", size: 30, help: "Sluiten", action: onClose)
            }
            .padding(.leading, 8)
            strip.padding(.horizontal, 8)
            if items.isEmpty {
                Text("–").font(.werk(size: 13)).foregroundStyle(ThingsColor.textSecondary).padding(.leading, 8)
            }
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(items) { item in
                            row(item, isOn: item.id == current, isRunning: item.id == running).id(item.id)
                        }
                    }
                }
                .scrollIndicators(.never)
                .onAppear { if let current { reader.scrollTo(current, anchor: .center) } }
                .onChange(of: lane) { if let current { reader.scrollTo(current, anchor: .center) } }
            }
        }
        .padding(EdgeInsets(top: 16, leading: 12, bottom: 12, trailing: 12))
        .frame(width: 340)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(ThingsColor.cardBackground.opacity(0.62)))
    }

    private func summary(_ items: [TimelineCategoryItem]) -> String {
        let total = items.reduce(0) { sum, item in sum + (item.end.map { $0.timeIntervalSince(item.start) } ?? 0) }
        let one = items.count == 1
        let noun = switch lane {
        case .windows, .app: one ? "venster" : "vensters"
        case .teamViewer: one ? "sessie" : "sessies"
        case .calls: one ? "gesprek" : "gesprekken"
        case .agenda: one ? "afspraak" : "afspraken"
        case .written: one ? "regel" : "regels"
        case .clips: "keer gekopieerd"
        case .more: ""
        }
        let count = "\(items.count) " + noun
        return total > 0 ? count + " · " + TimelineFormat.duration(total) : count
    }

    /// De hele dag in één baan, met de uren en het tijdstip; klikken kiest een tijdstip.
    private var strip: some View {
        let day = model.from...model.to
        let hours = model.to.timeIntervalSince(model.from) / 3600
        return VStack(spacing: 4) {
            TimelineTicks(range: day, step: (hours > 8 ? 3 : 1) * 3600, vertical: false)
                .frame(height: 16)
            TimelineLanes(model: model, lanes: [lane], range: day, vertical: false)
                .equatable()
                .frame(height: lane.height)
                .overlay { TimelinePlayhead(time: viewport.playhead, range: day, vertical: false) }
                .overlay {
                    GeometryReader { geo in
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { point in
                                let fraction = min(max(point.x / max(geo.size.width, 1), 0), 1)
                                onPick(model.from.addingTimeInterval(model.to.timeIntervalSince(model.from) * fraction))
                            }
                    }
                }
        }
    }

    private func row(_ item: TimelineCategoryItem, isOn: Bool, isRunning: Bool) -> some View {
        let showsEnd = item.end.map { $0.timeIntervalSince(item.start) >= 60 } ?? false
        return Button { onPick(item.start) } label: {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(TimelineFormat.time(item.start))
                        .font(.werk(size: 12.5, weight: .semibold))
                        .foregroundStyle(isOn ? ThingsColor.accent : ThingsColor.textPrimary)
                    if showsEnd, let end = item.end {
                        Text(TimelineFormat.time(end))
                            .font(.werk(size: 11.5))
                            .foregroundStyle(ThingsColor.textSecondary)
                    }
                }
                .monospacedDigit()
                .frame(width: 40, alignment: .trailing)
                Circle()
                    .fill(isOn ? ThingsColor.accent : item.tint == .none ? ThingsColor.textSecondary.opacity(0.45) : item.tint.dot)
                    .frame(width: 9, height: 9)
                    .padding(.top, 4)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.werk(size: 13.5, weight: .semibold))
                        .foregroundStyle(item.proposal ? Color.fieldLabel : ThingsColor.textPrimary)
                        .lineLimit(2)
                    if !item.detail.isEmpty {
                        Text(item.detail)
                            .font(.werk(size: 12))
                            .foregroundStyle(ThingsColor.textSecondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 7)
            .padding(.horizontal, 8)
            // De lijn van de tijdlijn door de stippen.
            .background(alignment: .leading) {
                Rectangle().fill(ThingsColor.separator).frame(width: 1.5).padding(.leading, 61.75)
            }
            .background {
                if isRunning {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(ThingsColor.accent.opacity(0.1))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
