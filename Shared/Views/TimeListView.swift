import SwiftData
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import UniformTypeIdentifiers
import WerkbankCore

struct CSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Lijst "Tijd schrijven": lopende timer bovenaan, daaronder de regels (nieuwste eerst).
struct TimeListView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    /// Alleen de regels die nog niet geschreven zijn (en wat loopt): de geschreven regels groeien jaar na jaar en komen
    /// pas uit de database als "Al geschreven" open staat (`WrittenTimeEntries`).
    @Query(filter: #Predicate<TimeEntry> { !$0.isWritten || $0.statusRaw == "running" },
           sort: \TimeEntry.createdAt, order: .reverse) private var entries: [TimeEntry]

    /// "Al geschreven" is standaard ingeklapt; de keuze blijft bewaard.
    @AppStorage("timeList.writtenExpanded") private var showWritten = false
    @State private var showSupport = false
    /// Uit het zoeken gekozen: even oplichten.
    @State private var flashID: UUID?
    /// Glas: hoe hoog het zichtbare deel van de lijst is en de voorstellenkaart erboven, zodat de tijdkaart altijd tot
    /// de vouw onderaan loopt.
    @State private var scrollHeight: CGFloat = 0
    @State private var morningHeight: CGFloat = 0
    #if os(macOS)
    @State private var showDayClose = false
    #endif

    /// De regels in één keer verdeeld (niet per onderdeel van de weergave opnieuw filteren en sorteren).
    @MainActor
    private struct Parts {
        var running: [TimeEntry] = []
        /// Nog te schrijven: bovenaan. Afgevinkte regels gaan naar "Al geschreven" onderaan.
        var toWrite: [TimeEntry] = []
        var outstanding: Double = 0

        init(_ entries: [TimeEntry]) {
            for entry in entries {
                if entry.status == .running { running.append(entry) } else { toWrite.append(entry) }
            }
            outstanding = TimerService.outstandingHours(toWrite)
        }
    }

    /// Hoeveel regels er al geschreven zijn (een telling in de database, zonder ze in te lezen).
    private var writtenCount: Int {
        (try? context.fetchCount(FetchDescriptor<TimeEntry>(predicate: WrittenTimeEntries.predicate))) ?? 0
    }

    var body: some View {
        let parts = Parts(entries)
        let running = parts.running.sorted { ($0.firstStart ?? $0.createdAt) < ($1.firstStart ?? $1.createdAt) }
        let toWrite = parts.toWrite
        let writtenCount = self.writtenCount
        let look = ThemeStore.shared.look
        return VStack(spacing: 0) {
            header(outstanding: parts.outstanding, count: toWrite.count)
            if look == .standaard { Rectangle().fill(ThingsColor.separator).frame(height: 1) }

            if entries.isEmpty && writtenCount == 0 {
                ThingsEmptyStateSymbol(symbol: "clock", text: "Nog geen tijdregels")
            } else {
                ScrollViewReader { proxy in
                ScrollView {
                    #if os(macOS)
                    // Voorstellen van de tijdlijn van de vorige werkdag (niet in de klantversie).
                    if !Klantversie.aan {
                        TimelineMorningCard(trigger: entries.count)
                            .padding(.horizontal, 12)
                            .padding(.top, 8)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { morningHeight = $0 }
                    }
                    #endif
                    LazyVStack(spacing: 0) {
                        // Eigen id: hetzelfde id als de rij eronder hield na stoppen de lopende rij vast.
                        ForEach(running, id: \.id) { entry in
                            RunningTimerRow(entry: entry)
                                .padding(.bottom, 6)
                                .id("lopend-\(entry.id)")
                        }
                        ForEach(Array(toWrite.enumerated()), id: \.element.id) { offset, entry in
                            TimeEntryRow(entry: entry, index: offset + 1)
                                .id(entry.id)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(ThingsColor.accent.opacity(flashID == entry.id ? 0.16 : 0)))
                        }
                        if showWritten {
                            WrittenTimeEntries()
                        } else if writtenCount > 0 {
                            WrittenHeader(count: writtenCount)
                        }
                    }
                    .animation(ThingsMotion.reorder, value: toWrite.map(\.id))
                    // Glas: de regels op een licht glazen kaart, zodat het raster niet door de tekst loopt. De kaart
                    // komt onderaan uit een sneetje in het papier.
                    .padding(.top, look == .glas ? 4 : 0)
                    .padding(.bottom, look == .glas ? 10 : 0)
                    .padding(.horizontal, look == .glas ? 12 : 0)
                    // Glas: de kaart loopt altijd tot de vouw onderaan, ook als de lijst kort is.
                    .frame(minHeight: look == .glas ? max(0, scrollHeight - 8 - morningHeight) : nil, alignment: .top)
                    .background { if look == .glas { SlitCard() } }
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .padding(.bottom, look == .glas ? 0 : 8)
                }
                // Glas: de vouw staat vast onderaan het zichtbare deel en de kaart schuift eronderdoor (eerst zag je
                // hem alleen helemaal onderaan de lijst).
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { scrollHeight = $0 }
                .overlay(alignment: .bottom) { if look == .glas { SlitFold().padding(.horizontal, 12) } }
                .padding(.bottom, look == .glas ? 16 : 0)
                #if os(macOS)
                // Een tijdregel gekozen in het zoeken: erheen scrollen (bij een geschreven regel eerst die lijst open).
                .onChange(of: SearchStore.shared.entryToShow) { _, id in
                    guard let id else { return }
                    SearchStore.shared.entryToShow = nil
                    let written = !toWrite.contains { $0.id == id } && !running.contains { $0.id == id }
                    if written { showWritten = true }
                    Task {
                        try? await Task.sleep(for: .milliseconds(written ? 300 : 50))
                        withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(id, anchor: .center) }
                        withAnimation(.easeOut(duration: 0.2)) { flashID = id }
                        try? await Task.sleep(for: .seconds(1.6))
                        withAnimation(.easeOut(duration: 0.6)) { flashID = nil }
                    }
                }
                #endif
                }
            }
            if look != .standaard {
                TimeTotalFooter(hours: parts.outstanding, count: toWrite.count,
                                perDay: look == .puls ? Self.hoursPerWeekday(toWrite) : [])
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
            }
        }
        // Tischsuper: een teakrand langs de buitenkant, zoals de platenspeler (de andere zit links van de mail).
        .padding(.trailing, look == .tischsuper ? 9 : 0)
        // Glas: het vervagende raster van de site onder de regels.
        .background {
            WindowGradient.inner(ThingsColor.timeListBackground)
            if look == .glas {
                GeometryReader { g in
                    GlassSpanGrid(size: g.size,
                              color: GlassPalette(dark: ThemeStore.shared.isDark).gridLine)
                }
            }
        }
        .overlay(alignment: .trailing) {
            if look == .tischsuper { ThemeParts.teak.frame(width: 9) }
        }
        .task { await ClientDirectory.shared.refresh() }   // logo's per klant
    }

}

/// "Al geschreven" opengeklapt: de kop en de regels, met een eigen vraag aan de database (alleen als hij open staat).
/// Glas: de kaart met tijdregels, die onderaan onder een dun vouwtje in het papier erachter vandaan komt (ontwerp
/// "Werkbank tijdkaart"): de kaart die naar de vouw toe donkerder wordt, een zachte schaduw achter de kaart die bij de
/// vouw verdwijnt, en de vouw zelf als lichte rand.
private struct SlitCard: View {
    private var dark: Bool { ThemeStore.shared.isDark }

    var body: some View {
        let card = UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14, style: .continuous)
        card.fill(dark ? Color.white.opacity(0.06) : Color.white.opacity(0.78))
            // De rand van de kaart verdwijnt in de vouw (geen lijn langs de onderkant).
            .overlay(card.strokeBorder(dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                .mask(VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 10)
                }))
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.black.opacity(dark ? 0.30 : 0.10))
                    .padding(.horizontal, -3)
                    .padding(.top, 4)
                    .padding(.bottom, 10)
                    .blur(radius: 9)
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.55),
                                                 .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
            }
    }
}

/// De onderkant van de tijdkaart: de kaart die naar de vouw toe donkerder wordt en de vouw zelf. Staat vast onderaan
/// het zichtbare deel van de lijst; de kaart schuift eronderdoor.
private struct SlitFold: View {
    private var dark: Bool { ThemeStore.shared.isDark }

    var body: some View {
        LinearGradient(stops: [.init(color: .black.opacity(0), location: 0),
                               .init(color: .black.opacity(dark ? 0.10 : 0.04), location: 0.55),
                               .init(color: .black.opacity(dark ? 0.24 : 0.12), location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: 28)
            .overlay(alignment: .bottom) { slit }
            .allowsHitTesting(false)
    }

    /// Het vouwtje, op de onderrand van de kaart en aan beide kanten 7 punten breder. Geen lijn: de kaart zakt er zacht
    /// onder weg en de omgevouwen rand vangt het licht. Schaduw alleen aan de binnenkant (de eigenaar), niet op het papier.
    private var slit: some View {
        VStack(spacing: 0) {
            // De kaart die onder de vouw verdwijnt.
            LinearGradient(colors: [.black.opacity(0), .black.opacity(dark ? 0.34 : 0.10)], startPoint: .top, endPoint: .bottom)
                .frame(height: 6)
                .mask(taper(.black, edge: 0.10))
            // De omgevouwen rand in het licht.
            LinearGradient(stops: [.init(color: .white.opacity(dark ? 0.06 : 0.4), location: 0),
                                   .init(color: .white.opacity(dark ? 0.16 : 1), location: 0.35),
                                   .init(color: .white.opacity(dark ? 0.03 : 0.2), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 3)
                .mask(taper(.black, edge: 0.07))
        }
        .padding(.horizontal, -7)
        .offset(y: 3)
        .frame(height: 0, alignment: .bottom)
        .allowsHitTesting(false)
    }

    private func taper(_ color: Color, edge: Double) -> LinearGradient {
        LinearGradient(stops: [.init(color: color.opacity(0), location: 0), .init(color: color, location: edge),
                               .init(color: color, location: 1 - edge), .init(color: color.opacity(0), location: 1)],
                       startPoint: .leading, endPoint: .trailing)
    }
}

private struct WrittenTimeEntries: View {
    static let predicate = #Predicate<TimeEntry> { $0.isWritten && $0.statusRaw != "running" }

    @Query(filter: WrittenTimeEntries.predicate) private var entries: [TimeEntry]

    var body: some View {
        // Eerst per regel de datum lezen, dan sorteren: elk veld van een opgeslagen regel lezen is traag, en sorteren
        // las het per vergelijking opnieuw (tienduizenden keren bij een lange lijst, bij elke weergave).
        let written = entries.map { ($0, $0.finishedAt ?? $0.createdAt) }.sorted { $0.1 > $1.1 }.map(\.0)
        if !written.isEmpty {
            WrittenHeader(count: written.count)
            ForEach(Array(written.enumerated()), id: \.element.id) { offset, entry in
                TimeEntryRow(entry: entry, index: offset + 1)
                    .id(entry.id)
            }
        }
    }
}

/// Uitklapbare kop onder de regels die nog geschreven moeten worden.
private struct WrittenHeader: View {
    let count: Int
    /// "Al geschreven" is standaard ingeklapt; de keuze blijft bewaard.
    @AppStorage("timeList.writtenExpanded") private var showWritten = false

    var body: some View {
        Button {
            withAnimation(ThingsMotion.reorder) { showWritten.toggle() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.werk(size: 10, weight: .semibold))
                    .rotationEffect(.degrees(showWritten ? 90 : 0))
                if ThemeStore.shared.look == .karmijn {
                    KarmijnLabel(text: "Al geschreven")
                    Text("\(count)").font(.werkSerif(size: 15, italic: true))
                } else if ThemeStore.shared.look == .spark {
                    // Een grijze sectie zoals Folders in Spark, met het aantal in een grijs chipje.
                    Text("Al geschreven")
                        .font(.werk(size: 11.5))
                    Text("\(count)")
                        .font(.werk(size: 11))
                        .monospacedDigit()
                        .padding(.horizontal, 6)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(ThingsColor.tagBackground))
                } else {
                    Text("Al geschreven")
                        .thingsFont(.heading)
                    Text("\(count)")
                        .thingsFont(.metadata)
                        .monospacedDigit()
                }
                Spacer()
            }
            .foregroundStyle(ThingsColor.textSecondary)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
        .accessibilityLabel("Al geschreven, \(count) regels, \(showWritten ? "uitgeklapt" : "ingeklapt")")
    }
}

private extension TimeListView {

    /// Nog te factureren uren per dag van deze week (maandag tot en met zondag), voor de staven van Puls.
    private static func hoursPerWeekday(_ entries: [TimeEntry]) -> [Double] {
        let calendar = Calendar.current
        var days = Array(repeating: 0.0, count: 7)
        guard let week = calendar.dateInterval(of: .weekOfYear, for: .now) else { return days }
        for entry in entries where entry.status == .finished && !entry.isWritten {
            let date = entry.firstStart ?? entry.createdAt
            guard week.contains(date) else { continue }
            days[(calendar.component(.weekday, from: date) + 5) % 7] += TimerService.billedHours(entry)
        }
        return days
    }

    /// Het plusje in de kop staat er alleen als de muis op de kop staat (`HeaderHover`: alleen de kop tekent opnieuw).
    private func header(outstanding: Double, count: Int) -> some View {
        HeaderHover { headerHover in
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            switch ThemeStore.shared.look {
            case .standaard:
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tijd schrijven")
                        .thingsFont(.heading)
                        .foregroundStyle(ThingsColor.accent)
                    Text("Nog te factureren: \(Billing.formatHours(outstanding)) u")
                        .thingsFont(.metadata)
                        .foregroundStyle(ThingsColor.textSecondary)
                        .monospacedDigit()
                }
            case .drukproef:
                VStack(alignment: .leading, spacing: 10) {
                    ThemedHeading(title: "Tijd schrijven", detail: "Te factureren (N°\(String(format: "%02d", count)))")
                    // Een kop in drie kleuren zoals op de poster.
                    (Text("\(DutchNumber.word(count)) \(count == 1 ? "regel" : "regels")").foregroundColor(ThingsColor.textPrimary)
                        + Text(" open -").foregroundColor(ThingsColor.today)
                        + Text("\nnog te schrijven.").foregroundColor(ThingsColor.textSecondary))
                        .font(.werk(size: 24, weight: .medium))
                        .kerning(-1.2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .principes:
                // Twee koppen naast elkaar met elk een regel erboven, zoals de affiche.
                HStack(alignment: .top, spacing: 14) {
                    RuledHeading(text: "Tijd\nschrijven")
                    RuledHeading(text: "Nog te\nfactureren")
                }
            case .wandklok:
                VStack(alignment: .leading, spacing: 6) {
                    Text("Tijd schrijven")
                        .font(.werk(size: 22, weight: .bold))
                        .kerning(-0.6)
                        .foregroundStyle(ThingsColor.textPrimary)
                    DashLabel(text: "nog te factureren")
                }
            case .tischsuper:
                VStack(alignment: .leading, spacing: 3) {
                    SuperscriptTitle(title: "Tijd schrijven", superscript: "\(count)")
                    ThemeParts.labelValue("Status", "nog te factureren")
                }
            case .rekenmachine:
                VStack(alignment: .leading, spacing: 3) {
                    ThemedHeading(title: "Tijd schrijven")
                    Text("Nog te factureren").font(.werk(size: 11.5)).foregroundStyle(ThingsColor.textPrimary)
                }
            case .karmijn:
                VStack(alignment: .leading, spacing: 4) {
                    KarmijnLabel(text: "Nog te factureren")
                    Text("TIJD SCHRIJVEN")
                        .font(.werkDisplay(size: 32))
                        .foregroundStyle(ThingsColor.today)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .displayTight(32)
                }
            case .telemetrie:
                VStack(alignment: .leading, spacing: 4) {
                    ThemedHeading(title: "Tijd schrijven", count: count)
                    HUDLabel(text: "Nog te factureren")
                }
            case .viertakt:
                VStack(alignment: .leading, spacing: 4) {
                    ThemedHeading(title: "Tijd schrijven", count: count)
                    EngineLabel(text: "Nog te factureren")
                }
            case .puls:
                VStack(alignment: .leading, spacing: 1) {
                    Text("Tijd schrijven")
                        .font(.werk(size: 17, weight: .bold))
                        .kerning(-0.2)
                        .foregroundStyle(ThingsColor.textPrimary)
                    Text("Nog te factureren").font(.werk(size: 12.5)).foregroundStyle(ThingsColor.textSecondary)
                }
            default:
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tijd schrijven")
                        .font(.werk(size: 15, weight: ThemeStore.shared.look == .spark ? .bold : .semibold))
                        .foregroundStyle(ThingsColor.textPrimary)
                    Text("Nog te factureren").font(.werk(size: 11.5)).foregroundStyle(ThingsColor.textSecondary)
                }
            }
            Spacer()
            #if os(macOS)
            // Dag afsluiten: alleen nog met ⇧⌘E (het knopje in de kop is weg).
            Button("") { showDayClose = true }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityLabel("Dag afsluiten")
                .sheet(isPresented: $showDayClose) {
                    DayCloseView()
                        .environment(appState)
                }
            #endif

            // iOS: de Magic Plus rechtsonder opent de tijdinvoer.
            #if os(macOS)
            Button { showSupport = true } label: {
                Image(systemName: "plus")
                    .font(.werk(size: 13, weight: .semibold))
                    .foregroundStyle(ThingsColor.accent)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .iconHover()
            .buttonStyle(.plain)
            .opacity(headerHover || showSupport ? 1 : 0)
            .allowsHitTesting(headerHover || showSupport)
            .help("Snelle support")
            .accessibilityLabel("Snelle support")
            .popover(isPresented: $showSupport, arrowEdge: .bottom) {
                SupportEntryView { showSupport = false }
                    .frame(width: 300)
                    .padding(12)
            }
            #endif
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        }
    }

}

/// Houdt de muis op de kop bij zonder dat de hele lijst (met de telling in de database) opnieuw tekent.
private struct HeaderHover<Content: View>: View {
    @ViewBuilder let content: (Bool) -> Content
    @State private var hover = false

    var body: some View {
        content(hover)
            .onHover { inside in withAnimation(.easeOut(duration: 0.15)) { hover = inside } }
    }
}

struct ThingsEmptyStateSymbol: View {
    let symbol: String
    var text: String? = nil

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.werk(size: 40))
                .foregroundStyle(ThingsColor.textTertiary.opacity(0.6))
            if let text {
                Text(text).thingsFont(.metadata).foregroundStyle(ThingsColor.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Lopende timer

struct RunningTimerRow: View {
    let entry: TimeEntry
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState

    private var karmijn: Bool { ThemeStore.shared.look == .karmijn }
    @ScaledMetric(relativeTo: .body) private var clientSize = ThingsTextStyle.todoTitleOpen.size - 1
    @ScaledMetric(relativeTo: .footnote) private var caseSize = ThingsTextStyle.metadata.size + 1

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if karmijn {
                    KarmijnStar().fill(ThingsColor.running).frame(width: 10, height: 10)
                } else {
                    Circle().fill(ThingsColor.running).frame(width: 9, height: 9)
                }
            }
            .accessibilityHidden(true)
            ClientLogo(name: entry.client, size: 18, keepsSpace: true)

            VStack(alignment: .leading, spacing: 1) {
                // Zelfde volgorde als de tijdregels eronder: klant boven, case eronder.
                if karmijn {
                    Text(entry.client.uppercased())
                        .font(.werk(size: 10, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(ThingsColor.textPrimary)
                        .lineLimit(1)
                    Text(entry.title)
                        .font(.werk(size: 11.5))
                        .foregroundStyle(ThingsColor.textSecondary)
                        .lineLimit(1)
                } else {
                    Text(entry.client)
                        .font(.werk(size: clientSize, weight: .medium))
                        .foregroundStyle(ThingsColor.textPrimary)
                        .lineLimit(1)
                    Text(entry.title)
                        .font(.werk(size: caseSize))
                        .foregroundStyle(ThingsColor.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)

            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                let time = Billing.formatHMS(entry.elapsed(at: timeline.date))
                if karmijn {
                    Text(time).font(.werkNumbers(size: 20)).foregroundStyle(ThingsColor.today)
                } else {
                    Text(time)
                        .thingsFont(.todoTitleOpen)
                        .monospacedDigit()
                        .foregroundStyle(ThingsColor.textPrimary)
                }
            }

            SmallIconButton(symbol: "pause.fill", label: "Pauze") {
                TimerService.pause(entry, in: context)
            }
            SmallIconButton(symbol: "stop.fill", label: "Stop") {
                appState.requestStop(entry, in: context)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background {
            // Karmijn: wat loopt staat in een rood kader, net als de lopende kaart.
            if karmijn {
                Rectangle().strokeBorder(ThemeParts.karmijn, lineWidth: 1)
            } else {
                RoundedRectangle(cornerRadius: ThingsMetrics.selectionRadius, style: .continuous)
                    .fill(ThingsColor.running.opacity(0.10))
            }
        }
    }
}

struct SmallIconButton: View {
    let symbol: String
    let label: String
    var tint: Color = ThingsColor.textPrimary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.werk(size: 10, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(Circle().fill(ThingsColor.tagBackground))
                .frame(width: ThingsMetrics.minTapTarget * 0.6, height: ThingsMetrics.minTapTarget * 0.6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

// MARK: - Overige regels

struct TimeEntryRow: View {
    let entry: TimeEntry
    /// Volgnummer in de lijst ("01."), alleen getoond in Karmijn.
    var index: Int? = nil
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    /// Opengeklapt: klant, case en uitgevoerd, elk met een kopieerknop (voor het boekhoudpakket).
    @State private var expanded = false
    /// Veld dat bewerkt wordt (dubbelklik).
    @State private var editingField: BookingField?
    @State private var isHovering = false
    /// Klant iets kleiner dan een kaarttitel, de case iets groter dan de gewone tweede regel (met Dynamic Type).
    @ScaledMetric(relativeTo: .body) private var clientSize = ThingsTextStyle.todoTitle.size - 1
    @ScaledMetric(relativeTo: .footnote) private var caseSize = ThingsTextStyle.metadata.size + 1
    @ScaledMetric(relativeTo: .footnote) private var dateSize = ThingsTextStyle.metadata.size - 0.5

    private var writtenBinding: Binding<TodoStatus> {
        Binding(
            get: { entry.isWritten ? .completed : .open },
            set: { TimerService.setWritten(entry, $0 == .completed, in: context) }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            summaryRow
            if expanded, entry.status != .running {
                BookingDetails(entry: entry, editing: $editingField)
                    .padding(.leading, 30)
                    .padding(.bottom, 10)
            }
        }
        .opacity(entry.isWritten && !expanded ? 0.55 : 1)
    }

    private var summaryRow: some View {
        Group {
            if ThemeStore.shared.look == .karmijn { karmijnSummary } else { plainSummary }
        }
        .frame(minHeight: 44)
        .help(entry.status == .finished
              ? entry.workDescription + (entry.correctionSeconds != 0
                  ? "\nGemeten \(Billing.formatHM(entry.accumulated)) u, te factureren \(Billing.formatHours(TimerService.billedHours(entry))) u"
                  : "")
              : "")
        .contextMenu {
            if entry.status == .finished {
                Button(entry.isWritten ? "Markeer als niet geschreven" : "Markeer als geschreven") {
                    TimerService.setWritten(entry, !entry.isWritten, in: context)
                }
            }
            Button("Verwijderen", role: .destructive) {
                TimerService.discard(entry, in: context)   // via discard: ⌘Z zet hem terug
            }
        }
    }

    private var plainSummary: some View {
        HStack(spacing: 8) {
            // Glas: even groot als het vinkje van een subtaak op een kaart (12).
            TodoCheckbox(status: writtenBinding, title: entry.title)
                .disabled(entry.status != .finished)
                .help(entry.status == .finished ? "Geschreven in het facturatiesysteem" : "Stop eerst de timer")
            ClientLogo(name: entry.client, size: 16, keepsSpace: true)

            // Bovenaan de klant, met wanneer de regel is ingevoerd; daaronder de case.
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(clientLine)
                        .font(.werk(size: clientSize))
                        .strikethrough(entry.isWritten)
                        .foregroundStyle(entry.isWritten ? ThingsColor.textSecondary : ThingsColor.textPrimary)
                        .lineLimit(1)
                        .modifier(gestures(.client))
                    if !entry.dictatedFields.isEmpty { DictatedMark() }
                    Text(entryDate)
                        .font(.werk(size: dateSize))
                        .foregroundStyle(ThingsColor.textTertiary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .layoutPriority(-1)
                        .modifier(gestures(.date))
                }
                Group {
                    if ThemeStore.shared.look == .tischsuper {
                        ThemeParts.labelValue("Case", caseLine, size: caseSize)
                    } else {
                        Text(caseLine)
                            .font(.werk(size: caseSize))
                            .foregroundStyle(ThingsColor.textSecondary)
                    }
                }
                .lineLimit(1)
                .modifier(gestures(.caseTitle))
            }
            .contentShape(Rectangle())
            .modifier(gestures(.caseTitle))
            Spacer(minLength: 4)

            if entry.status == .finished { expandButton }

            trailingTimeView
                // "1,25 u" blijft op één regel, ook in een smal paneel.
                .lineLimit(1)
                .fixedSize()
                .contentShape(Rectangle())
                .modifier(gestures(.hours))

            if entry.status == .finished { copyButton }

            controls
        }
        // Principes: een regel van 2 pt boven elke rij, zoals de lijst met principes.
        .overlay(alignment: .top) {
            if ThemeStore.shared.look == .principes {
                Rectangle().fill(ThemeParts.rowRule).frame(height: 2)
            }
        }
    }

    /// De duur rechts, zoals het thema cijfers toont.
    @ViewBuilder private var trailingTimeView: some View {
        switch ThemeStore.shared.look {
        case .puls:
            Text(trailingTime)
                .font(.werkNumbers(size: 15, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ThingsColor.textPrimary)
        case .tischsuper:
            Text(trailingTime)
                .font(.werk(size: 15, weight: .ultraLight))
                .monospacedDigit()
                .foregroundStyle(ThingsColor.textPrimary)
        case .drukproef:
            Text(trailingTime)
                .font(.werkNumbers(size: 11))
                .foregroundStyle(ThingsColor.textPrimary)
        case .spark:
            Text(trailingTime)
                .font(.werk(size: 11.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(ThingsColor.textPrimary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(ThingsColor.tagBackground))
        case .telemetrie:
            Text(trailingTime)
                .font(.werkNumbers(size: 15, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ThingsColor.textPrimary)
        case .viertakt:
            Text(trailingTime)
                .font(.werk(size: 13.5, weight: .bold))
                .kerning(-0.3)
                .monospacedDigit()
                .foregroundStyle(ThingsColor.textPrimary)
        default:
            Text(trailingTime)
                .thingsFont(.todoTitle)
                .monospacedDigit()
                .foregroundStyle(ThingsColor.textSecondary)
        }
    }

    /// Karmijn: rood volgnummer (ook het vinkje voor geschreven), titel in kapitalen, duur in schreef en een haarlijn
    /// erboven; uitklappen en kopiëren verschijnen bij aanwijzen.
    private var karmijnSummary: some View {
        HStack(alignment: .top, spacing: 12) {
            writtenIndex
            ClientLogo(name: entry.client, size: 16, keepsSpace: true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(clientLine.uppercased())
                        .font(.werk(size: 10, weight: .bold))
                        .tracking(0.6)
                        .strikethrough(entry.isWritten)
                        .foregroundStyle(entry.isWritten ? ThingsColor.textSecondary : ThingsColor.textPrimary)
                        .lineLimit(1)
                        .modifier(gestures(.client))
                    if !entry.dictatedFields.isEmpty { DictatedMark() }
                    Text(entryDate)
                        .font(.werk(size: 10))
                        .foregroundStyle(ThingsColor.textTertiary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .layoutPriority(-1)
                        .modifier(gestures(.date))
                }
                Text(caseLine)
                    .font(.werk(size: 11.5))
                    .foregroundStyle(ThingsColor.textSecondary)
                    .lineLimit(1)
                    .modifier(gestures(.caseTitle))
            }
            .contentShape(Rectangle())
            .modifier(gestures(.caseTitle))
            Spacer(minLength: 4)

            if entry.status == .finished {
                expandButton.opacity(isHovering || expanded ? 1 : 0)
                copyButton.opacity(isHovering ? 1 : 0)
            }

            Text(trailingTime)
                .font(.werkSerif(size: 17))
                .foregroundStyle(ThingsColor.textPrimary)
                .contentShape(Rectangle())
                .modifier(gestures(.hours))

            controls
        }
        .padding(.vertical, 10)
        .overlay(alignment: .top) { Rectangle().fill(ThingsColor.separator).frame(height: 1) }
        .onHover { isHovering = $0 }
    }

    /// Karmijn: het volgnummer is de knop voor "geschreven"; bij aanwijzen een leeg vakje, daarna een vinkje.
    private var writtenIndex: some View {
        let canMark = entry.status == .finished
        return Button {
            TimerService.setWritten(entry, !entry.isWritten, in: context)
        } label: {
            Group {
                if entry.isWritten {
                    Image(systemName: "checkmark").font(.werk(size: 10, weight: .bold))
                } else if isHovering && canMark {
                    Rectangle().strokeBorder(ThingsColor.running, lineWidth: 1).frame(width: 11, height: 11)
                } else {
                    Text(index.map { String(format: "%02d.", $0) } ?? "")
                        .font(.werk(size: 11, weight: .bold))
                        .monospacedDigit()
                }
            }
            .foregroundStyle(ThingsColor.running)
            .frame(width: 22, height: 15, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canMark)
        .help(canMark ? "Geschreven in het facturatiesysteem" : "Stop eerst de timer")
        .accessibilityLabel(entry.isWritten ? "Geschreven" : "Markeer als geschreven")
    }

    /// Klik klapt open of dicht; dubbelklik klapt open en zet `field` meteen in bewerkmodus.
    private func gestures(_ field: BookingField) -> OpenGestures {
        OpenGestures(entry: entry, field: field, expanded: $expanded, editingField: $editingField)
    }

    private var expandButton: some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() }
        } label: {
            Image(systemName: "chevron.down")
                .font(.werk(size: 10, weight: .semibold))
                .rotationEffect(.degrees(expanded ? 180 : 0))
                .foregroundStyle(ThingsColor.textTertiary)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(expanded ? "Inklappen" : "Klant, case en uitgevoerd tonen om te kopiëren")
    }

    /// Case en uitgevoerd in één keer, voor het documentatiepakket.
    private var copyButton: some View {
        CopyButton(text: BookingDetails.documentationText(entry), symbol: "doc.on.clipboard",
                   help: "Case en uitgevoerd kopiëren")
    }

    /// Onder de klant: de case, bij een gepauzeerde timer met de pauze erbij. Geen bron (To-do/Support): een regel uit
    /// een kaarttimer ziet er na het stoppen hetzelfde uit als een snelle invoer.
    private var caseLine: String {
        var text = entry.title
        if entry.status == .paused {
            text += entry.interruptions > 0 ? " · Pauze · \(entry.interruptions)× onderbroken" : " · Pauze"
        }
        return text
    }

    /// Zonder klant een streepje, zodat de case op zijn eigen regel blijft.
    private var clientLine: String {
        let client = entry.client.trimmingCharacters(in: .whitespacesAndNewlines)
        return client.isEmpty ? "—" : client
    }

    /// Wanneer de regel is ingevoerd: "do 29 okt 14:05".
    private var entryDate: String {
        "\(DutchDate.weekdayAndDay(entry.createdAt)) \(DutchDate.time(entry.createdAt))"
    }

    private var trailingTime: String {
        switch entry.status {
        case .finished: return "\(Billing.formatHours(TimerService.billedHours(entry))) u"
        default:        return Billing.formatHM(entry.accumulated)
        }
    }

    @ViewBuilder private var controls: some View {
        switch entry.status {
        case .notStarted:
            SmallIconButton(symbol: "play.fill", label: "Start", tint: ThingsColor.accent) {
                TimerService.start(entry, in: context)
            }
        case .paused:
            SmallIconButton(symbol: "play.fill", label: "Hervat", tint: ThingsColor.accent) {
                TimerService.start(entry, in: context)
            }
            SmallIconButton(symbol: "stop.fill", label: "Stop") {
                appState.requestStop(entry, in: context)
            }
        case .running, .finished:
            EmptyView()
        }
    }
}

/// Klik klapt een regel open; dubbelklik klapt open en zet het aangeklikte veld (klant, datum, case, uren) meteen in
/// bewerkmodus. Een lopende timer niet (die staat in `RunningTimerRow`); uren alleen bij een afgeronde regel.
private struct OpenGestures: ViewModifier {
    let entry: TimeEntry
    let field: BookingField
    @Binding var expanded: Bool
    @Binding var editingField: BookingField?

    func body(content: Content) -> some View {
        content
            // Eerst dubbelklik, dan enkele klik: anders wint de enkele klik altijd.
            .onTapGesture(count: 2) {
                guard entry.status != .running else { return }
                withAnimation(.easeOut(duration: 0.15)) { expanded = true }
                editingField = BookingDetails.canEdit(field, of: entry) ? field : nil
            }
            .onTapGesture {
                guard entry.status != .running else { return }
                withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() }
            }
    }
}

// MARK: - Voor het boekhoudpakket

/// Klant, case en uitgevoerd van een afgeronde regel: aan te passen en per veld te kopiëren.
/// Velden van een afgeronde regel die je met een dubbelklik aanpast.
enum BookingField: Hashable {
    case client, caseTitle, performed, hours, date

    /// Het ingesproken veld dat hierbij hoort.
    var dictated: DictatedField? {
        switch self {
        case .client: .client
        case .caseTitle: .caseTitle
        case .performed: .performed
        case .hours, .date: nil
        }
    }

    var label: String {
        switch self {
        case .client: "Klant"
        case .caseTitle: "Case"
        case .performed: "Uitgevoerd"
        case .hours: "Uren"
        case .date: "Datum"
        }
    }
}

/// Klant, case, uitgevoerd, uren en datum: dubbelklik om aan te passen (Return bewaart, Esc annuleert, ⌘Z draait
/// terug), per regel kopiëren. Uren alleen bij een afgeronde regel (een gepauzeerde timer meet nog).
private struct BookingDetails: View {
    @Bindable var entry: TimeEntry
    @Binding var editing: BookingField?
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    @State private var draft = ""
    @State private var cancelled = false
    @State private var hovered: BookingField?
    @FocusState private var focused: Bool

    /// Zoals het in het documentatiepakket komt.
    static func documentationText(_ entry: TimeEntry) -> String {
        "Case: \(entry.title)\nUitgevoerd: \(entry.workDescription)"
    }

    static func canEdit(_ field: BookingField, of entry: TimeEntry) -> Bool {
        field != .hours || entry.status == .finished
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            row(.client)
            VStack(alignment: .leading, spacing: 6) {
                row(.caseTitle, copy: entry.title.isEmpty ? "" : "Case: \(entry.title)")
                row(.performed, copy: entry.workDescription.isEmpty ? "" : "Uitgevoerd: \(entry.workDescription)")
            }
            // Case en uitgevoerd in één keer, met een streepje langs beide regels.
            .overlay(alignment: .leading) {
                HStack(spacing: 2) {
                    CopyButton(text: entry.title.isEmpty && entry.workDescription.isEmpty ? ""
                                   : Self.documentationText(entry),
                               symbol: "doc.on.clipboard", help: "Case en uitgevoerd kopiëren")
                    RoundedRectangle(cornerRadius: 1)
                        .fill(ThingsColor.separator)
                        .frame(width: 2)
                }
                .offset(x: -30)
            }
            if Self.canEdit(.hours, of: entry) { row(.hours) }
            row(.date)
        }
        .thingsFont(.notes)
        .onChange(of: editing, initial: true) { old, new in
            if let old, old != new, !cancelled { save(old, draft) }
            cancelled = false
            draft = new.map(value) ?? ""
            if new != nil, new != .client { Task { @MainActor in focused = true } }
        }
        .onChange(of: focused) { _, isFocused in
            // Ernaast klikken bewaart (het klantveld bewaart met Return).
            if !isFocused, let field = editing, field != .client { editing = nil }
        }
    }

    private func value(_ field: BookingField) -> String {
        switch field {
        case .client: entry.client == TimerService.noClient ? "" : entry.client
        case .caseTitle: entry.title
        case .performed: entry.workDescription
        case .hours: Billing.formatHours(TimerService.billedHours(entry))
        case .date: EntryDateText.text(entry.createdAt)
        }
    }

    /// `copy`: alleen case en uitgevoerd hebben een eigen kopieerknop, zichtbaar als je over de regel gaat.
    private func row(_ field: BookingField, copy: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(field.label)
                .font(.werk(size: 12, weight: .semibold))
                .foregroundStyle(Color.fieldLabel)
                .frame(width: 70, alignment: .leading)
            Group {
                if editing == field {
                    editor(field)
                        .onKeyPress(.escape) {
                            cancelled = true
                            editing = nil
                            return .handled
                        }
                } else {
                    let text = value(field)
                    Text(text.isEmpty ? "—" : text)
                        .foregroundStyle(text.isEmpty || field == .hours || field == .date
                                         ? ThingsColor.textSecondary : ThingsColor.textPrimary)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { editing = field }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if editing != field, let dictated = field.dictated, entry.dictatedFields.contains(dictated) {
                DictatedMark()
            }
            if let copy {
                // Doorzichtig in plaats van weg: de tekst springt niet als de knop verschijnt.
                CopyButton(text: copy)
                    .opacity(hovered == field ? 1 : 0)
            }
        }
        .onHover { inside in
            if inside { hovered = field } else if hovered == field { hovered = nil }
        }
    }

    @ViewBuilder private func editor(_ field: BookingField) -> some View {
        switch field {
        case .client:
            ClientField(text: $draft, autofocus: true, onCommit: { editing = nil })
        case .performed:
            TextField("", text: $draft, axis: .vertical)
                .lineLimit(1...8)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit { editing = nil }
        #if os(macOS)
        case .date where ThemeStore.shared.look == .glas:
            // Glas: draaiwielen voor dag, uur en minuut; Return bewaart, Esc laat het zoals het was.
            DateReel(date: Binding(get: { EntryDateText.parse(draft, base: entry.createdAt) ?? entry.createdAt },
                                   set: { draft = EntryDateText.text($0) }),
                     through: Date(), minuteStep: 1, width: 172, focusOnAppear: true)
                .onKeyPress(.return) { editing = nil; return .handled }
        #endif
        case .caseTitle, .hours, .date:
            TextField("", text: $draft)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit { editing = nil }
        }
    }

    /// Bewaart één veld; ⌘Z zet de vorige waarden terug.
    private func save(_ field: BookingField, _ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let before = Values(entry)
        switch field {
        case .client:
            entry.client = TimerService.normalized(trimmed)
        case .caseTitle:
            guard !trimmed.isEmpty else { return }
            entry.title = trimmed
        case .performed:
            entry.workDescription = trimmed
        case .hours:
            guard let hours = Self.parseHours(trimmed) else {
                if !trimmed.isEmpty { appState.announce("Uren niet herkend: \(trimmed)", seconds: 3) }
                return
            }
            entry.accumulated = hours * 3600 + entry.correctionSeconds
        case .date:
            guard let date = EntryDateText.parse(trimmed, base: entry.createdAt) else {
                if !trimmed.isEmpty { appState.announce("Datum niet herkend: \(trimmed)", seconds: 3) }
                return
            }
            // Op de minuut gelijk: niets veranderd (anders zou ⌘Z een lege stap krijgen).
            guard EntryDateText.text(date) != EntryDateText.text(entry.createdAt) else { return }
            TimerService.move(entry, to: date)
        }
        // Zelf aangepast: nagelezen, dus geen microfoon meer.
        if Values(entry) != before, let dictated = field.dictated { entry.dictatedFields.remove(dictated) }
        let after = Values(entry)
        guard after != before else { return }
        TimerService.save(context)
        let id = entry.id
        let context = context
        UndoCenter.shared.record("Tijdregel aanpassen", undo: {
            if let entry = TimerService.entry(withID: id, in: context) { before.apply(to: entry); TimerService.save(context) }
        }, redo: {
            if let entry = TimerService.entry(withID: id, in: context) { after.apply(to: entry); TimerService.save(context) }
        })
    }

    /// "0,25", "0.5", "1", "1:30" → uren.
    static func parseHours(_ text: String) -> Double? {
        let parts = text.split(separator: ":")
        let hours: Double?
        if parts.count == 2, let h = Double(parts[0]), let m = Double(parts[1]) {
            hours = h + m / 60
        } else {
            hours = Double(text.replacingOccurrences(of: ",", with: "."))
        }
        guard let hours, hours > 0, hours < 24 else { return nil }
        return hours
    }

    private struct Values: Equatable {
        var client: String
        var title: String
        var performed: String
        var accumulated: TimeInterval
        var dictated: String
        var createdAt: Date
        var firstStart: Date?
        var lastStart: Date?
        var finishedAt: Date?

        init(_ entry: TimeEntry) {
            client = entry.client
            title = entry.title
            performed = entry.workDescription
            accumulated = entry.accumulated
            dictated = entry.dictatedRaw
            createdAt = entry.createdAt
            firstStart = entry.firstStart
            lastStart = entry.lastStart
            finishedAt = entry.finishedAt
        }

        func apply(to entry: TimeEntry) {
            entry.client = client
            entry.title = title
            entry.workDescription = performed
            entry.accumulated = accumulated
            entry.dictatedRaw = dictated
            entry.createdAt = createdAt
            entry.firstStart = firstStart
            entry.lastStart = lastStart
            entry.finishedAt = finishedAt
        }
    }
}

/// Ingesproken en nog niet zelf aangepast: nalezen voordat je kopieert.
struct DictatedMark: View {
    var body: some View {
        Image(systemName: "mic.fill")
            .font(.werk(size: 10, weight: .semibold))
            .foregroundStyle(ThingsColor.accent)
            .help("Ingesproken")
            .accessibilityLabel("Ingesproken")
    }
}

/// Kopieert tekst naar het klembord; het icoon wordt even een vinkje.
struct CopyButton: View {
    let text: String
    var symbol = "doc.on.doc"
    var help = "Kopiëren"
    @State private var copied = false

    var body: some View {
        Button {
            #if os(macOS)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            #else
            UIPasteboard.general.string = text
            #endif
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                copied = false
            }
        } label: {
            Image(systemName: copied ? "checkmark" : symbol)
                .font(.werk(size: 11, weight: .semibold))
                .foregroundStyle(copied ? Color.green : ThingsColor.textSecondary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .iconHover()
        .buttonStyle(.plain)
        .disabled(text.isEmpty)
        .help(help)
        .accessibilityLabel("Kopieer")
    }
}

/// Totaal nog te factureren onderaan Tijd schrijven, zoals het thema het toont.
private struct TimeTotalFooter: View {
    let hours: Double
    /// Aantal regels dat nog geschreven moet worden.
    var count = 0
    /// Uren per dag van deze week, maandag eerst (alleen Puls).
    var perDay: [Double] = []

    private var text: String {
        let minutes = Int((hours * 60).rounded())
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    var body: some View {
        switch ThemeStore.shared.look {
        case .drukproef:
            VStack(alignment: .leading, spacing: 6) {
                Rectangle().fill(ThingsColor.separator).frame(height: 1).padding(.bottom, 12)
                Text(text)
                    .font(.werkNumbers(size: 48))
                    .tracking(-1.8)
                    .foregroundStyle(ThingsColor.today)
                HStack(spacing: 10) {
                    Rectangle().fill(ThingsColor.textSecondary).frame(width: 14, height: 1)
                    Text("TOTAAL TE FACTUREREN").font(.werk(size: 10, weight: .medium)).foregroundStyle(ThingsColor.textPrimary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .principes:
            // De blauwe capsule van de affiche, met het luidsprekerrooster rechts.
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Totaal").font(.werk(size: 11)).opacity(0.8)
                    Text(text).font(.werk(size: 20, weight: .medium)).monospacedDigit()
                }
                Spacer(minLength: 4)
                PosterGrille(color: Color(hex: 0x062C52), columnWidth: 28)
            }
            .foregroundStyle(Color.white)
            .padding(.leading, 20)
            .padding(.trailing, 18)
            .padding(.vertical, 10)
            .background(Capsule().fill(ThingsColor.accent))
        case .sneeuwwitje:
            // Een witte kaart met het totaal op een schaal van 0 tot 8 uur.
            VStack(spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Totaal").font(.werk(size: 11.5)).foregroundStyle(ThingsColor.textSecondary)
                    Spacer()
                    Text(text).font(.werk(size: 22, weight: .medium)).monospacedDigit().foregroundStyle(ThingsColor.textPrimary)
                }
                TuningBar(fraction: hours / 8, labels: ["0", "2", "4", "6", "8"])
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: ThingsMetrics.cardRadius, style: .continuous)
                .fill(ThingsColor.cardBackground)
                .shadow(color: ThingsColor.cardShadow, radius: 12, y: 6))
        case .karmijn:
            // Het totaal groot in een rood kader, met het label ernaast.
            HStack(alignment: .center, spacing: 14) {
                Text(text)
                    .font(.werkNumbers(size: 42))
                    .foregroundStyle(ThingsColor.textPrimary)
                    .lineLimit(1)
                    .displayTight(42)
                VStack(alignment: .leading, spacing: 2) {
                    KarmijnLabel(text: "Totaal", size: 9.5)
                    KarmijnLabel(text: "Te factureren", size: 9.5)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .overlay(Rectangle().strokeBorder(ThemeParts.karmijn, lineWidth: 1))
        case .rekenmachine:
            // Het totaal in lcd-cijfers op het scherm.
            LCDPanel(radius: 10) {
                HStack {
                    Text("TOTAAL").font(.werk(size: 9)).tracking(0.9).foregroundStyle(ThemeParts.lcdLabel)
                    Spacer()
                    LCDDigits(text: text, size: 24)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        case .wandklok:
            // Het totaal groot en vet, zoals de prijs op het horlogeblad.
            VStack(alignment: .leading, spacing: 3) {
                Rectangle().fill(ThingsColor.separator).frame(height: 1).padding(.bottom, 9)
                DashLabel(text: "totaal", size: 11)
                Text(text)
                    .font(.werk(size: 34, weight: .bold))
                    .kerning(-1)
                    .monospacedDigit()
                    .foregroundStyle(ThingsColor.textPrimary)
                Text("\(count) \(count == 1 ? "regel" : "regels")")
                    .font(.werk(size: 11))
                    .foregroundStyle(ThingsColor.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .tischsuper:
            // De voetregel van het RT 20-blad naast het totaal, dun en groot.
            VStack(spacing: 10) {
                Rectangle().fill(ThingsColor.separator).frame(height: 1)
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        ThemeParts.labelValue("Totaal", "te factureren")
                        ThemeParts.labelValue("Regels", "\(count)")
                    }
                    Spacer()
                    Text(text)
                        .font(.werk(size: 34, weight: .ultraLight))
                        .kerning(-1.2)
                        .monospacedDigit()
                        .foregroundStyle(ThingsColor.textPrimary)
                }
            }
        case .telemetrie:
            // Een uitleespaneel: label en totaal, en een blokjesbalk tot een werkdag van acht uur.
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        HUDLabel(text: "Totaal te factureren")
                        HUDLabel(text: "\(count) \(count == 1 ? "regel" : "regels")", color: ThingsColor.textTertiary)
                    }
                    Spacer()
                    Text(text)
                        .font(.werkNumbers(size: 34, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(ThingsColor.textPrimary)
                }
                SegmentBar(fraction: hours / 8, segments: 32, height: 9)
                HStack {
                    HUDLabel(text: "0", color: ThingsColor.textTertiary, size: 8.5)
                    Spacer()
                    HUDLabel(text: "8 u", color: ThingsColor.textTertiary, size: 8.5)
                }
            }
            .padding(12)
            .background(ChamferedRect(cut: 10).fill(ThingsColor.cardBackground))
            .overlay(ChamferedRect(cut: 10).strokeBorder(ThingsColor.separator, lineWidth: 1))
        case .viertakt:
            // Zoals het toerental: groot en rood, de schaal tot acht uur rechts, de toerenteller eronder.
            VStack(alignment: .leading, spacing: 5) {
                Rectangle().fill(ThingsColor.separator).frame(height: 1).padding(.bottom, 8)
                HStack(alignment: .lastTextBaseline) {
                    Text(text)
                        .font(.werkNumbers(size: 46, weight: .bold))
                        .kerning(-1.8)
                        .monospacedDigit()
                        .foregroundStyle(ThingsColor.running)
                    Spacer()
                    Text("8:00").font(.werk(size: 11)).monospacedDigit().foregroundStyle(ThingsColor.textSecondary)
                }
                RevGauge(fraction: hours / 8, height: 6)
                HStack {
                    EngineLabel(text: "0", size: 8.5)
                    Spacer()
                    EngineLabel(text: "Te factureren", size: 8.5)
                }
                Text("\(count) \(count == 1 ? "regel" : "regels")")
                    .font(.werk(size: 12))
                    .foregroundStyle(ThingsColor.textPrimary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .puls:
            // Het totaal groot en groen tot een werkdag van acht uur, de ring ernaast en de dagen van deze week.
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Totaal").font(.werk(size: 12.5)).foregroundStyle(ThingsColor.textSecondary)
                        PulsValue(value: text, unit: "/8 U", size: 34, color: Puls.groen.big)
                    }
                    Spacer()
                    PulsRing(fraction: hours / 8, hue: Puls.groen, size: 54, lineWidth: 9, double: true)
                }
                if perDay.count == 7 {
                    PulsDayBars(values: perDay, labels: ["MA", "DI", "WO", "DO", "VR", "ZA", "ZO"], hue: Puls.groen,
                                today: (Calendar.current.component(.weekday, from: .now) + 5) % 7,
                                maximum: max(4, perDay.max() ?? 0))
                }
            }
            .padding(.top, 6)
            .background(alignment: .bottom) {
                PulsGlow(hue: Puls.groen, width: 320, height: 170, light: 0.2, dark: 0.16).offset(y: 60)
            }
            .accessibilityElement(children: .combine)
        case .etiket:
            // Twee getallen groot in smalle kapitalen, zoals de cijfers op de website: het totaal en het aantal regels.
            VStack(alignment: .leading, spacing: 10) {
                Rectangle().fill(ThingsColor.separator).frame(height: 1)
                HStack(alignment: .top, spacing: 22) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(text).font(.werkPoster(size: 40)).foregroundStyle(ThingsColor.running)
                        EtiketLabel(text: "Totaal")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(format: "%02d", count)).font(.werkPoster(size: 40)).foregroundStyle(ThingsColor.textPrimary)
                        EtiketLabel(text: count == 1 ? "Regel" : "Regels")
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .diskette:
            // Het totaal groot in de schreefletter, in oranje, onder de streepjes van een titelbalk.
            VStack(alignment: .leading, spacing: 6) {
                Pinstripes(lines: 3)
                HStack(alignment: .firstTextBaseline) {
                    DisketteLabel(text: "Totaal")
                    Spacer()
                    Text(text)
                        .font(.werkTitle(size: 40))
                        .foregroundStyle(ThingsColor.running)
                }
                Text("\(count) \(count == 1 ? "regel" : "regels")")
                    .font(.werk(size: 12))
                    .foregroundStyle(ThingsColor.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .glas, .spark, .standaard:
            VStack(spacing: 10) {
                Rectangle().fill(ThingsColor.separator).frame(height: 1)
                HStack(alignment: .firstTextBaseline) {
                    Text("Totaal").font(.werk(size: 11.5)).foregroundStyle(ThingsColor.textSecondary)
                    Spacer()
                    Text(text)
                        .font(.werk(size: 20, weight: ThemeStore.shared.look == .spark ? .bold : .light))
                        .monospacedDigit()
                        .foregroundStyle(ThingsColor.textPrimary)
                }
            }
        }
    }
}
