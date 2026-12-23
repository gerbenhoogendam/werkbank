import AppKit
import Observation
import SwiftUI

/// Een paneel dat boven op het hoofdvenster ligt (mail of Claude-analyse), in plaats van een los venster.
enum PanelKind: Hashable, Identifiable {
    case mail(MailRef)
    case claude
    case event(AgendaEvent)
    /// Een nieuwe afspraak (uit de maandagenda, die zelf geen editor in een dagkolom heeft).
    case newEvent(start: Date, end: Date)
    case compose(ComposeRef)

    var isEvent: Bool {
        switch self {
        case .event, .newEvent: true
        default: false
        }
    }

    /// Mail en opstellen openen en sluiten met de Duo-vouw (`DuoFold`); de rest vervaagt.
    var foldsLikeDuo: Bool {
        switch self {
        case .mail, .compose: true
        case .claude, .event, .newEvent: false
        }
    }

    var id: String {
        switch self {
        case .compose(let ref): "compose-\(ref.id)"
        case .event(let event): "event-\(event.id)"
        case .newEvent(let start, _): "new-event-\(start.timeIntervalSince1970)"
        case .mail(let ref): "mail-\(ref.messageID)"
        case .claude: "claude"
        }
    }
}

/// Welke panelen open staan. Maximaal twee; opent er een derde, dan verdwijnt de oudste.
@MainActor
@Observable
final class PanelStore {
    static let shared = PanelStore()

    private(set) var panels: [PanelKind] = []
    /// Panelen waarvan nu een afbeelding boven het venster wegvouwt (`DuoWindowFold`); het paneel zelf verdwijnt meteen.
    private(set) var ghostedIDs: Set<String> = []
    /// Panelen waarin je iets doet (antwoord, analyse, invoer). Die sluiten niet bij een klik ernaast.
    @ObservationIgnored private var engagedIDs: Set<String> = []

    /// Mail- en Claude-panelen: daarvoor gaat de rest van de app in de blur.
    var hasFocusPanels: Bool { panels.contains { !$0.isEvent } }

    /// Een mail geopend vanuit het zoeken: het zoeken staat op de linkerhelft, de mail op de rechter (geen vervaging,
    /// het zoeken blijft te gebruiken).
    private(set) var besideSearch = false
    /// Ruimte langs de randen en tussen het zoeken en de mail.
    static let besideMargin: CGFloat = 16
    static let besideTop: CGFloat = 20

    var isBesideSearch: Bool {
        besideSearch && MailModeStore.shared.sheet == .search
            && panels.contains { if case .mail = $0 { true } else { false } }
    }

    /// Dubbelklik op een zoekresultaat: de vorige mail vouwt als afbeelding weg en de nieuwe vouwt meteen vanuit onder
    /// open naast het zoeken. De stand wordt gezet vóór de panelen veranderen, zodat de rest nooit even vervaagt.
    func openBesideSearch(_ ref: MailRef) {
        besideSearch = true
        let previous = panels.filter { if case .mail = $0 { true } else { false } }
        remove(previous.filter { $0.id != PanelKind.mail(ref).id }, part: .mailClose)
        open(.mail(ref), besideSearch: true)
    }

    func markEngaged(_ id: String) { engagedIDs.insert(id) }

    /// Esc in de werkbank: de laatst geopende mail sluiten en de nieuwste mail van het gesprek op ongelezen zetten (ook
    /// als hij al gelezen was; de rest van het gesprek blijft gelezen).
    /// Niet als je erin bezig bent (een antwoord typen). `false`: er was geen mail om te sluiten.
    func closeMailAsUnread() -> Bool {
        guard let panel = panels.last(where: { if case .mail = $0 { true } else { false } }),
              case .mail(let ref) = panel, !engagedIDs.contains(panel.id) else { return false }
        // Naast het zoeken alleen dicht (niet ongelezen: het is een zoekresultaat).
        if !isBesideSearch {
            OpenedUnread.restore(threadID: ref.threadID, fallbackMessageID: ref.messageID, account: ref.account)
        }
        close(panel)
        return true
    }

    /// Klik naast de panelen: sluit wat alleen gelezen werd. Afspraken regelen dat zelf (wijzigingen gaan voor).
    func closeUnengaged() {
        remove(panels.filter { !$0.isEvent && !engagedIDs.contains($0.id) }, part: .mailClose)
    }

    func open(_ panel: PanelKind, besideSearch: Bool = false) {
        if WindowRouter.openInWindow(panel) { return }
        self.besideSearch = besideSearch
        ghostedIDs.remove(panel.id)
        withAnimation(panel.foldsLikeDuo ? DuoFold.opening(.mailOpen) : .easeOut(duration: 0.18)) {
            panels.removeAll { $0.id == panel.id }
            panels.append(panel)
            if panels.count > 2 { panels.removeFirst(panels.count - 2) }
        }
        engagedIDs.formIntersection(Set(panels.map(\.id)))
    }

    func close(_ panel: PanelKind) {
        remove([panel], part: .mailClose)
    }

    /// `archived`: in Glas zakt de mail in het water, zonder vouw.
    /// `snapshot: false` als het paneel net niet in beeld was (slepen naar een andere mailbox): dan geen afbeelding.
    func closeMail(messageID: String, archived: Bool = false, snapshot: Bool = true) {
        guard let panel = panels.first(where: { $0.id == "mail-\(messageID)" }) else { return }
        remove([panel], part: .mailClose, archived: archived, snapshot: snapshot)
    }

    /// Zonder vouw of overgang weg (losgesleept: het paneel stond al onzichtbaar en wordt een los venster).
    func closeMailInstantly(messageID: String) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { panels.removeAll { $0.id == "mail-\(messageID)" } }
        engagedIDs.remove("mail-\(messageID)")
    }

    /// Alle mailpanelen van een gesprek (na archiveren).
    func closeThread(_ threadID: String) {
        remove(panels.filter { panel in
            if case .mail(let ref) = panel { return ref.threadID == threadID }
            return false
        }, part: .mailClose, archived: true)
    }

    /// Na versturen: het gesprek of opstelblok vouwt weg.
    func closeAfterSending(id: String) {
        guard let panel = panels.first(where: { $0.id == id }) else { return }
        remove([panel], part: .send)
    }

    /// Mail en opstellen: eerst een afbeelding laten wegvouwen (echt matglas), anders de benaderde vouw van het paneel.
    private func remove(_ closing: [PanelKind], part: FoldSpeed, archived: Bool = false, snapshot: Bool = true) {
        // Al onderweg: na het archiveren verdwijnt de mail ook uit de lijst, en dat sluit het paneel nog eens.
        let closing = closing.filter { !ghostedIDs.contains($0.id) }
        guard !closing.isEmpty else { return }
        engagedIDs.subtract(closing.map(\.id))
        var ghosted: Set<String> = []
        for panel in closing where snapshot && panel.foldsLikeDuo {
            // Glas: verstuurd is de mail al als vlucht vertrokken (`SendFlight`), gearchiveerd zakt hij in het water
            // (`WaterDrop`); het paneel is meteen weg, zonder vouw.
            let sinks = archived && ThemeStore.shared.look == .glas
            if sinks { WaterDrop.shared.sink(panel.id) }
            if sinks || (part == .send && SendFlight.isFresh) {
                ghosted.insert(panel.id)
            } else if DuoWindowFold.shared.foldAway(panelID: panel.id, part: part) { ghosted.insert(panel.id) }
        }
        let live = closing.filter { !ghosted.contains($0.id) }
        if !live.isEmpty {
            let liveIDs = Set(live.map(\.id))
            withAnimation(live.contains(where: \.foldsLikeDuo) ? DuoFold.closing(part) : .easeOut(duration: 0.18)) {
                panels.removeAll { liveIDs.contains($0.id) }
            }
        }
        guard !ghosted.isEmpty else { return }
        ghostedIDs.formUnion(ghosted)
        Task { @MainActor in
            // Eerst de overgang zonder vouw laten gelden, dan weghalen; de rest schuift gewoon op.
            try? await Task.sleep(for: .milliseconds(20))
            withAnimation(.easeOut(duration: 0.18)) { panels.removeAll { ghosted.contains($0.id) } }
            try? await Task.sleep(for: .milliseconds(400))
            ghostedIDs.subtract(ghosted)
        }
    }
}

/// Het gelezen zetten bij openen, zodat Esc daarna op ongelezen kan zetten: dat wacht tot het gelezen zetten bij Gmail
/// klaar is (anders kan dat het alsnog overschrijven).
@MainActor
enum OpenedUnread {
    private static var readTasks: [String: Task<Void, Never>] = [:]
    /// De nieuwste mail per gesprek, zoals het gesprek geladen is.
    private static var newest: [String: String] = [:]

    static func noteNewest(threadID: String, messageID: String?) {
        newest[threadID] = messageID
    }

    static func markRead(threadID: String, account: String?) {
        readTasks[threadID] = Task { await GmailSession.shared.setUnread(false, threadID: threadID, account: account) }
    }

    /// Alleen de nieuwste mail weer ongelezen; nog niet geladen: de mail die je aanklikte.
    static func restore(threadID: String, fallbackMessageID: String, account: String?) {
        let read = readTasks.removeValue(forKey: threadID)
        let messageID = newest[threadID] ?? fallbackMessageID
        Task {
            await read?.value
            await GmailSession.shared.markUnread(messageID: messageID, threadID: threadID, account: account)
        }
    }
}

/// Legt de open panelen in het midden van het venster: één paneel in het midden, twee naast elkaar. De breedte is te
/// verslepen (één paneel aan zijn randen, twee aan de lijn ertussen) en blijft bewaard; dubbelklik zet terug. Tijdens
/// het slepen van een mail worden ze onzichtbaar, zodat de doelen vrij liggen.
struct PanelOverlay: View {
    private let store = PanelStore.shared
    private let dragState = MailDragState.shared

    /// Eén paneel: deel van de breedte (standaard 60%, zoals ±20% ruimte links en rechts). Niet bewaard: elke mail
    /// opent weer zo, ook als je de vorige smal had gesleept.
    @State private var singleWidth = PanelOverlay.defaultSingle
    /// Twee panelen: het deel voor het linker.
    @AppStorage("panels.split") private var split = PanelOverlay.defaultSplit
    @State private var dragStart: Double?

    static let defaultSingle = 0.6
    static let defaultSplit = 0.5
    private static let singleRange = 0.35...0.96
    private static let splitRange = 0.25...0.75

    var body: some View {
        // Twee panelen, of een mail naast het zoeken: in hetzelfde vak als de tegels en het zoeken (binnen de rand van het
        // venster), met dezelfde ruimte langs de randen en ertussen als het zoeken.
        let paired = store.panels.count >= 2 || store.isBesideSearch
        GeometryReader { geo in
            let single = store.panels.count < 2
            let beside = single && store.isBesideSearch
            let height = max(geo.size.height - 40, 1)
            let available = max(geo.size.width - PanelStore.besideMargin * 2, 1)
            HStack(spacing: 0) {
                ForEach(Array(store.panels.enumerated()), id: \.element.id) { index, panel in
                    if !single, index == 1 {
                        SplitDivider(isHorizontalLine: false, label: "Schuif de verdeling tussen de panelen",
                                     fill: .clear,
                                     onChanged: { translation in
                                         let start = dragStart ?? split
                                         dragStart = start
                                         split = clamp(start + Double(translation) / available, Self.splitRange)
                                     },
                                     onEnded: { dragStart = nil },
                                     onReset: { split = Self.defaultSplit })
                            .frame(width: PanelStore.besideMargin)
                    }
                    PanelChrome(panel: panel)
                        .transition(panel.foldsLikeDuo
                                    ? AnyTransition.duoFold(height: height,
                                                            hidesInstantly: store.ghostedIDs.contains(panel.id))
                                    : AnyTransition.opacity.combined(with: .scale(scale: 0.97)))
                        .frame(width: beside ? max((geo.size.width - PanelStore.besideMargin * 3) / 2, 1)
                               : width(of: index, single: single, available: available, total: geo.size.width))
                        .frame(maxHeight: .infinity)
                        .overlay(alignment: .leading) { if single && !beside { edge(sign: -1, total: geo.size.width) } }
                        .overlay(alignment: .trailing) { if single && !beside { edge(sign: 1, total: geo.size.width) } }
                }
            }
            // Naast het zoeken: op de rechterhelft, met ruimte langs de rand.
            .padding(.trailing, beside ? PanelStore.besideMargin : 0)
            .frame(width: geo.size.width, alignment: beside ? .trailing : .center)
            .padding(.vertical, PanelStore.besideTop)
            .opacity(dragState.isDragging ? 0 : 1)
            .allowsHitTesting(!dragState.isDragging)
            .animation(.easeOut(duration: 0.15), value: dragState.isDragging)
            .onChange(of: store.panels.isEmpty) { _, empty in if empty { singleWidth = Self.defaultSingle } }
        }
        .padding(paired ? ThemeStore.shared.look.panelGap : 0)
    }

    private func width(of index: Int, single: Bool, available: Double, total: Double) -> Double {
        if single { return total * clamp(singleWidth, Self.singleRange) }
        let left = (available - PanelStore.besideMargin) * clamp(split, Self.splitRange)
        return index == 0 ? left : available - PanelStore.besideMargin - left
    }

    /// Een rand van het enkele paneel: slepen maakt het aan beide kanten even veel breder of smaller.
    private func edge(sign: Double, total: Double) -> some View {
        Color.clear
            .frame(width: 8)
            .contentShape(Rectangle())
            .offset(x: sign * 4)
            .onHover { inside in (inside ? NSCursor.resizeLeftRight : NSCursor.arrow).set() }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    let start = dragStart ?? singleWidth
                    dragStart = start
                    singleWidth = clamp(start + sign * 2 * Double(value.translation.width) / max(total, 1), Self.singleRange)
                }
                .onEnded { _ in dragStart = nil })
            .simultaneousGesture(TapGesture(count: 2).onEnded { singleWidth = Self.defaultSingle })
            .accessibilityLabel("Schuif de breedte van het paneel")
    }

    private func clamp(_ value: Double, _ range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

private struct PanelChrome: View {
    let panel: PanelKind

    var body: some View {
        Group {
            switch panel {
            case .mail(let ref):
                MailWindowView(ref: ref)
                    .overlay(alignment: .topTrailing) {
                        PanelCloseButton(help: "Sluiten") { PanelStore.shared.close(panel) }
                    }
            case .claude:
                ClaudeAnalysisView()
            case .compose(let ref):
                ComposeView(ref: ref)
                    .overlay(alignment: .topTrailing) {
                        PanelCloseButton(help: "Sluiten zonder te versturen") { PanelStore.shared.close(panel) }
                    }
            case .event(let event):
                EventDetailView(target: .existing(event)) { PanelStore.shared.close(panel) }
            case .newEvent(let start, let end):
                EventDetailView(target: .new(start: start, end: end)) { PanelStore.shared.close(panel) }
            }
        }
        // Precies zo breed als het paneel: inhoud met een grotere minimumbreedte (opmaakbalk bij twee panelen) werd
        // anders gecentreerd en stak buiten de rand, met kale stroken naast de kop.
        .frame(minWidth: 0, maxWidth: .infinity)
        .background(PanelProbe(panelID: panel.id))
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(glas ? Color.white.opacity(ThemeStore.shared.isDark ? 0.1 : 0.7) : ThingsColor.separator))
        .shadow(color: ThingsColor.cardShadow, radius: 18, x: 0, y: 6)
    }

    private var glas: Bool { ThemeStore.shared.look == .glas }
    /// Glas: ruimere ronde hoeken, zoals de bladen.
    private var radius: CGFloat { glas ? 22 : 12 }
}

/// Het kruisje rechtsboven in een paneel. Glas: een rond glazen knopje; anders het gevulde kruisje van macOS.
struct PanelCloseButton: View {
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if ThemeStore.shared.look == .glas {
                Image(systemName: "xmark")
                    .font(.werk(size: 11, weight: .semibold))
                    .foregroundStyle(ThingsColor.textPrimary)
                    .frame(width: 28, height: 28)
                    .background { GlasSheen(shape: Circle(), raised: false, interactive: true) }
                    .contentShape(Circle())
                    .padding(10)
            } else {
                Image(systemName: "xmark.circle.fill")
                    .font(.werk(size: 17))
                    .foregroundStyle(ThingsColor.textTertiary)
                    .padding(10)
            }
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}
