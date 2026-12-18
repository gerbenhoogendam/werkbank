import SwiftUI
import WerkbankCore

/// Rechts in de tijdlijn: wat bij de zoekvraag past, uit alle opgenomen dagen (vensters en tabbladen, TeamViewer,
/// gesprekken, ook van de iPhone, en wat er gekopieerd is), per dag. Aanklikken springt naar die dag en dat tijdstip.
struct TimelineSearchColumn: View {
    let hits: [TimelineSearchHit]
    let searching: Bool
    let onPick: (TimelineSearchHit) -> Void
    let onClose: () -> Void

    var body: some View {
        let days = Dictionary(grouping: hits, by: \.day).sorted { $0.key > $1.key }
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Zoeken")
                        .font(.werk(size: 22, weight: .bold))
                        .tracking(-0.5)
                        .foregroundStyle(ThingsColor.textPrimary)
                    Text(searching && hits.isEmpty ? "…" : hits.count == 1 ? "1 treffer" : "\(hits.count) treffers")
                        .font(.werk(size: 12.5))
                        .foregroundStyle(ThingsColor.textSecondary)
                }
                Spacer(minLength: 8)
                ABRoundButton(systemImage: "xmark", size: 30, help: "Sluiten", action: onClose)
            }
            .padding(.leading, 8)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    ForEach(days, id: \.key) { day, list in
                        Section {
                            ForEach(list) { hit in row(hit) }
                        } header: {
                            Text(TimelineFormat.day(day))
                                .font(.werk(size: 12, weight: .semibold))
                                .foregroundStyle(ThingsColor.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(ThingsColor.cardBackground.opacity(0.9))
                        }
                    }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(EdgeInsets(top: 16, leading: 12, bottom: 12, trailing: 12))
        .frame(width: 340)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(ThingsColor.cardBackground.opacity(0.62)))
    }

    private func row(_ hit: TimelineSearchHit) -> some View {
        Button { onPick(hit) } label: {
            HStack(alignment: .top, spacing: 10) {
                Text(TimelineFormat.time(hit.start))
                    .font(.werk(size: 12.5, weight: .semibold))
                    .foregroundStyle(ThingsColor.textPrimary)
                    .monospacedDigit()
                    .frame(width: 40, alignment: .trailing)
                icon(hit).padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(hit.title.isEmpty ? hit.app : hit.title)
                        .font(.werk(size: 13.5, weight: .semibold, design: hit.kind == .clip ? .monospaced : .default))
                        .foregroundStyle(ThingsColor.textPrimary)
                        .lineLimit(2)
                    Text(detail(hit))
                        .font(.werk(size: 12))
                        .foregroundStyle(ThingsColor.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 7)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func icon(_ hit: TimelineSearchHit) -> some View {
        switch hit.kind {
        case .window: TimelineAppIcon(name: hit.app, bundleID: hit.bundleID)
        case .teamViewer: symbol("arrow.left.arrow.right")
        case .call: symbol("phone.fill")
        case .clip: symbol("doc.on.clipboard")
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.werk(size: 10, weight: .semibold))
            .foregroundStyle(ThingsColor.textSecondary)
            .frame(width: 16, height: 16)
    }

    private func detail(_ hit: TimelineSearchHit) -> String {
        let kind = switch hit.kind {
        case .window: hit.title.isEmpty ? "" : hit.app
        case .teamViewer: "TeamViewer"
        case .call: hit.app == "Bellen" ? "Gesprek" : "Gesprek · " + hit.app
        case .clip: "Gekopieerd" + (hit.app.isEmpty ? "" : " · " + hit.app)
        }
        let duration = hit.total >= 60 ? TimelineFormat.duration(hit.total) : ""
        let times = hit.count > 1 ? "\(hit.count)×" : ""
        return [kind, duration, times].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
