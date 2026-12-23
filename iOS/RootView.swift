import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import WerkbankCore

/// De iPhone-app (nieuw ontwerp, canvas "Werkbank iOS"): vier onderdelen onder een eigen tabbalk in de stijl Etiket.
/// Snelle acties op het beginscherm openen nog steeds de tijdinvoer.
struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSize
    @Query(filter: #Predicate<TimeEntry> { $0.statusRaw == "running" }) private var running: [TimeEntry]

    private let outbox = PhoneOutbox.shared
    private let lock = PhoneLock.shared

    @State private var navigation = PhoneNavigation.shared
    /// Verbetering: eerst het scherm vastleggen, dan het blad.
    @State private var feedback: FeedbackStart?
    /// Een mailto-link of `.ics`-bestand van buiten; met Face ID aan pas na ontgrendelen.
    @State private var pendingLink: URL?
    @State private var linkCompose: PhoneComposeRequest?
    @State private var linkInvite: LinkInvite?

    /// Liggend op de iPhone.
    private var landscape: Bool { verticalSize == .compact }

    var body: some View {
        @Bindable var state = appState
        @Bindable var mailOutbox = outbox

        ZStack {
            // De tabbalk onder de inhoud, niet eroverheen: dan valt niets (zoals de pen van Mail) erachter. Liggend een
            // smalle strook links. Eén `AnyLayout`, zodat de onderdelen bij draaien niet opnieuw beginnen.
            let layout = landscape ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                if landscape {
                    PhTabRail(tab: $navigation.tab, timerRunning: !running.isEmpty)
                }
                Group {
                    switch navigation.tab {
                    case .mail: MailHome()
                    case .agenda: AgendaHome()
                    case .tijd: TijdHome()
                    case .tijdlijn: TijdlijnHome()
                    case .board: BoardHome()
                    case .contacten: ContactenHome()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .modifier(PhArriving(value: navigation.tab))
                // Glas: na versturen of archiveren ongedaan maken op de plek van de grote knop rechtsonder.
                .overlay(alignment: .bottomTrailing) {
                    // In een open mail op de hoogte van zijn rij knoppen.
                    let inMail = navigation.tab == .mail && PhoneUndo.shared.mailOpen
                    if Ph.isGlas, let pending = outbox.pending {
                        PhoneOutboxBar(pending: pending)
                            .padding(.trailing, inMail ? PhSize.pad : PhSize.pad + 14)
                            .padding(.bottom, inMail ? 3 : 14)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    } else if Ph.isGlas, let item = PhoneUndo.shared.pending {
                        // In een open mail links naast de archiveerknop: doortikken blijft archiveren.
                        PhoneUndoBar(item: item)
                            .padding(.trailing, inMail ? PhSize.pad + PhSize.row + 12 : PhSize.pad + 14)
                            .padding(.bottom, inMail ? 3 : 14)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
                if !landscape {
                    PhTabBar(tab: $navigation.tab, timerRunning: !running.isEmpty)
                }
            }
            // Het toetsenbord van een opstelscherm duwt de pagina erachter niet omhoog (dat zag je bij het sluiten: de
            // lijst en de tabbalk sprongen even boven het toetsenbord).
            .ignoresSafeArea(.keyboard, edges: .bottom)

            // Wisselen van onderdeel: het vorige scherm klapt hierboven naar achter.
            PhFoldOverlay()

            // Etiket: verstuurd of gearchiveerd, met ongedaan maken, boven de tabbalk.
            if !Ph.isGlas, outbox.pending != nil || PhoneUndo.shared.pending != nil {
                VStack(spacing: 8) {
                    Spacer()
                    if let item = PhoneUndo.shared.pending {
                        PhoneUndoBar(item: item)
                    }
                    if let pending = outbox.pending {
                        PhoneOutboxBar(pending: pending)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 72)
                .transition(.phArrive)
            }

            // Boven de tabbalk, net als Ongedaan maken (anders ligt de pil op de tabbalk).
            PhToastOverlay(message: appState.toast)
                .padding(.bottom, landscape ? 0 : 72)

            PhBuildStamp()

            if lock.isLocked {
                PhoneLockScreen()
                    .transition(.opacity)
            }
        }
        .phScreen()
        .background(PhWindowReader().frame(width: 0, height: 0))
        .preferredColorScheme(Ph.isDark ? .dark : .light)
        .scrollIndicators(.never)
        .phFlipCover(isPresented: $navigation.searching) {
            PhoneGlobalSearch()
        }
        .phFlipCover(item: $state.timeEntry) { start in
            TimeEntrySheet(start: start) { appState.timeEntry = nil }
        }
        .sheet(item: $feedback) { start in
            FeedbackDictationSheet(screenshot: start.screenshot)
                .presentationDetents([.large])
        }
        .sheet(item: $state.stopContext) { stop in
            if let entry = TimerService.entry(withID: stop.entryID, in: context) {
                StopSheet(entry: entry, defaultEnd: stop.defaultEnd)
                    .presentationDetents([.large])
                    .presentationDragIndicator(Ph.isGlas ? .visible : .automatic)
            }
        }
        // Ongedaan maken (of versturen mislukt): het opstelscherm weer open met dezelfde inhoud.
        .phFlipCover(item: $mailOutbox.reopen) { request in
            PhoneComposeView(request: request)
        }
        .phFlipCover(item: $linkCompose) { request in
            PhoneComposeView(request: request)
        }
        .sheet(item: $linkInvite) { invite in
            AgendaEventEditor(mode: .invite(invite.event))
                .presentationBackground { PhPaper() }
        }
        .onReceive(NotificationCenter.default.publisher(for: WidgetShare.requestNotification)) { _ in
            takeWidgetRequest()
        }
        .onChange(of: running.count) { _, _ in WidgetBridge.update(in: context) }
        // Zolang er tijd loopt blijft het scherm aan (de app staat dan open om de tijd te zien lopen).
        .onChange(of: running.isEmpty, initial: true) { _, none in UIApplication.shared.isIdleTimerDisabled = !none }
        .onOpenURL { url in
            if lock.isLocked { pendingLink = url } else { open(url) }
        }
        .onChange(of: lock.isLocked) { _, locked in
            guard !locked, let url = pendingLink else { return }
            pendingLink = nil
            open(url)
        }
        .task {
            // De kolommen van het bord moeten er zijn voordat een blad ze toont (een taak uit een mail).
            BoardService.ensureColumns(in: context)
            FeedbackRound.shared.install(appState: appState)
            if lock.isLocked { Task { await lock.unlock() } }
            // Na het eerste beeld (niet ervoor): het webproces opwarmen, zodat de eerste mail niet op WebKit wacht.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                PhoneMailWebView.warmUp()
            }
            PhoneDictation.shared.refresh()
            await PhonePreferencesSync.shared.pull()
            PhoneStars.shared.reload()
        }
        // Het spraakmodel uit het geheugen als de app weg is; terug in beeld gaat een onderbroken download verder.
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                WidgetBridge.update(in: context)
                PhoneDictation.shared.unload()
                PhoneOutbox.shared.flush()
                PhoneLock.shared.didEnterBackground()
                PhoneTimeReminder.update(in: context)
            case .active:
                PhThemeStore.shared.followSystem()
                takeWidgetRequest()
                WidgetBridge.update(in: context)
                PhoneLock.shared.didBecomeActive()
                PhoneDictation.shared.refresh()
                Task {
                    await PhonePreferencesSync.shared.pull()
                    PhThemeStore.shared.reload()
                    PhoneStars.shared.reload()
                    await PhoneGmail.shared.reloadAll()
                }
            default: break
            }
        }
        // Glas: de tekstcursor (en wat je selecteert) is overal oranje, ook in alles wat hierboven opent.
        .tint(Ph.isGlas ? Ph.lime : nil)
    }
}

extension RootView {
    /// mailto: opent Nieuwe mail met alles ingevuld; een `.ics` opent de afspraak om in de agenda te zetten.
    func open(_ url: URL) {
        // Links uit de widgets: zwoegbank://agenda, zwoegbank://mail, zwoegbank://tijd[/inspreken|/typen].
        if url.scheme?.lowercased() == "zwoegbank" {
            switch url.host?.lowercased() {
            case "agenda": navigation.tab = .agenda
            case "mail": navigation.showInbox()
            case "tijd":
                navigation.tab = .tijd
                switch url.path.lowercased() {
                case "/inspreken": appState.timeEntry = .voice
                case "/typen": appState.timeEntry = .keyboard
                default: break
                }
            default: break
            }
            return
        }
        if url.scheme?.lowercased() == "mailto" {
            guard let prefill = MailtoLink.parse(url.absoluteString) else { return }
            navigation.tab = .mail
            linkCompose = PhoneComposeRequest(mode: .new, to: prefill.to, subject: prefill.subject,
                                              body: prefill.body, cc: prefill.cc)
            if !prefill.bcc.isEmpty { appState.showToast("Bcc niet overgenomen: \(prefill.bcc)", seconds: 4) }
            return
        }
        guard url.isFileURL else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            appState.showToast("Bestand niet te lezen")
            return
        }
        let document = ICSParser.parse(text)
        guard let event = document.events.first else {
            appState.showToast("Geen afspraak in dit bestand")
            return
        }
        if document.method == "CANCEL" {
            appState.showToast("Afzegging: \(event.title)", seconds: 4)
            return
        }
        navigation.tab = .agenda
        linkInvite = LinkInvite(event: event)
    }
}

extension RootView {
    /// Inspreken of typen gevraagd vanuit een widget of het bedieningspaneel.
    func takeWidgetRequest() {
        guard let request = WidgetShare.takeRequest() else { return }
        switch request.mode {
        case "voice": appState.timeEntry = .voice
        case "keyboard": appState.timeEntry = .keyboard
        case "stop": stopFromWidget(at: request.at)
        default: break
        }
    }

    /// Stop uit het bedieningspaneel: de timer die het laatst liep bevriezen op het moment van de tik en de
    /// stopsheet openen, net als STOP in Tijd.
    private func stopFromWidget(at moment: Date) {
        let descriptor = FetchDescriptor<TimeEntry>(predicate: #Predicate<TimeEntry> { $0.statusRaw == "running" || $0.statusRaw == "paused" })
        let active = (try? context.fetch(descriptor)) ?? []
        guard let entry = active.max(by: { ($0.lastStart ?? .distantPast) < ($1.lastStart ?? .distantPast) }) else {
            appState.showToast("Geen lopende timer")
            return
        }
        navigation.tab = .tijd
        let end = TimerService.freezeForStop(entry, in: context, now: min(moment, Date()))
        appState.stopContext = StopContext(entryID: entry.id, defaultEnd: end)
        WidgetBridge.update(in: context)
    }
}

struct LinkInvite: Identifiable {
    let id = UUID()
    let event: ICSEvent
}

/// Welk onderdeel open staat; snelle acties op het icoon zetten het van buitenaf.
@MainActor @Observable
final class PhoneNavigation {
    static let shared = PhoneNavigation()
    var tab: PhTab = .mail
    /// Vanuit het zoeken: de tijdlijn opent op deze dag.
    var timelineDay: Date?
    /// Het zoeken over alles (de loep naast de tabbalk).
    var searching = false
    /// Hoog na "Mail" op het icoon: Mail gaat terug naar de inbox (geen open mail, niet aan het kiezen).
    var inboxRequest = 0

    func showInbox() {
        tab = .mail
        inboxRequest += 1
    }
}

enum PhTab: String, CaseIterable {
    case mail, agenda, tijd, tijdlijn, board, contacten

    var title: String {
        switch self {
        case .mail: "Mail"
        case .agenda: "Agenda"
        case .tijd: "Tijd"
        case .tijdlijn: "Tijdlijn"
        case .board: "Board"
        case .contacten: "Contacten"
        }
    }

    var symbol: String {
        switch self {
        case .mail: "envelope"
        case .agenda: "calendar"
        case .tijd: "clock"
        case .tijdlijn: "calendar.day.timeline.left"
        case .board: "rectangle.split.3x1"
        case .contacten: "person.crop.circle"
        }
    }
}

/// De melding na een handeling. Glas: een vlak van berijpt glas dat opgroeit vanaf 80% en vervagend weggaat (Toast van
/// liquidglass.onemorethink.dev); anders de zwarte pil van de app.
struct PhToastOverlay: View {
    let message: String?

    var body: some View {
        if Ph.isGlas {
            VStack {
                Spacer()
                if let message {
                    Text(message)
                        .font(Ph.text(14, .semibold))
                        .foregroundStyle(Ph.ink)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(Ph.card.opacity(0.6)))
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(Ph.isDark ? 0.12 : 0.7), lineWidth: 1))
                        .shadow(color: Ph.shade.opacity(Ph.isDark ? 0.5 : 0.16), radius: 14, y: 6)
                        .padding(.horizontal, PhSize.pad)
                        // Boven de plus (58 hoog, 14 boven de tabbalk): een lange melding lag er half overheen.
                        .padding(.bottom, 82)
                        .transition(.phArrive)
                        .id(message)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(message == nil ? PhMotion.leave : PhMotion.arrive, value: message)
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
        } else {
            ToastOverlay(message: message)
        }
    }
}

/// De tabbalk: inktlijn erboven, het gekozen onderdeel limoen en verzonken; een oranje stip als er tijd loopt.
struct PhTabBar: View {
    @Binding var tab: PhTab
    let timerRunning: Bool
    @Namespace private var lens
    /// Glas: de lens is onderweg naar het nieuwe onderdeel (dan is hij helderder en iets uitgerekt).
    @State private var travelling = false

    var body: some View {
        Group {
            if Ph.isGlas { glas } else { etiket }
        }
        // Waar de tabbalk begint: tot daar klapt het scherm weg bij wisselen.
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear { PhFold.tabBarTop = proxy.frame(in: .global).minY }
                .onChange(of: proxy.frame(in: .global).minY) { _, top in PhFold.tabBarTop = top }
        })
    }

    private func pick(_ item: PhTab) {
        guard item != tab else { return }
        PhFold.foldAway(above: PhFold.tabBarTop)
        tab = item
        // Onderweg is de lens helder glas dat iets uitrekt; aangekomen wordt hij weer het witte vlak (Tabs).
        withAnimation(.easeOut(duration: 0.1)) { travelling = true }
        withAnimation(PhMotion.press.delay(0.16)) { travelling = false }
    }

    /// Glas: een zwevende glazen capsule, het gekozen onderdeel wit erin; een oranje stip als er tijd loopt.
    private var glas: some View {
        HStack(spacing: 8) {
        HStack(spacing: 2) {
            ForEach(PhTab.allCases, id: \.self) { item in
                let on = item == tab
                Button { pick(item) } label: {
                    // Alleen het icoon: de naam van het onderdeel staat al als titel op het scherm.
                    Image(systemName: item.symbol)
                        .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(on ? Ph.ink : Ph.ink2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .matchedGeometryEffect(id: item, in: lens, isSource: true)
                    .overlay(alignment: .topTrailing) {
                        if item == .tijd && timerRunning {
                            Circle().fill(Ph.lime).frame(width: 7, height: 7)
                                .shadow(color: Ph.lime, radius: 4)
                                .padding(.top, 9).padding(.trailing, 24)
                                .accessibilityLabel("Tijd loopt")
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        // Eén lens die naar het gekozen onderdeel glijdt, achter de iconen.
        .background {
            Capsule().fill((Ph.isDark ? Color(hex: 0x3A3B41) : .white).opacity(travelling ? 0.6 : 1))
                .shadow(color: Ph.shade.opacity(Ph.isDark ? 0.5 : 0.14), radius: travelling ? 9 : 5, y: 2)
                .scaleEffect(x: travelling ? 1.08 : 1, y: travelling ? 0.92 : 1)
                .matchedGeometryEffect(id: tab, in: lens, isSource: false)
        }
        .padding(5)
        .frame(height: 58)
        .background(PhGlass())
            // Zoeken over alles, vanaf elk onderdeel.
            Button { PhoneNavigation.shared.searching = true } label: {
                Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .medium))
            }
            .buttonStyle(PhIconButtonStyle(size: 58))
            .accessibilityLabel("Zoeken")
        }
        .padding(.horizontal, PhSize.pad)
        .padding(.top, 6)
        .padding(.bottom, 2)
        .background(PhPaper().ignoresSafeArea(edges: .bottom))
        .animation(PhMotion.slide, value: tab)
    }

    private var etiket: some View {
        HStack(spacing: 6) {
            ForEach(PhTab.allCases, id: \.self) { item in
                let on = item == tab
                Button {
                    guard item != tab else { return }
                    // Het huidige scherm klapt naar achter; het nieuwe staat er al (de tabbalk blijft staan).
                    PhFold.foldAway(above: PhFold.tabBarTop)
                    tab = item
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 17, weight: .medium))
                        Text(item.title.phCaps)
                            .font(Ph.text(10, .semibold))
                            .phTracking(1.6)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(on ? Ph.onAccent : Ph.ink2)
                    .frame(maxWidth: .infinity, minHeight: 49)
                    .background {
                        if on {
                            PhRect().fill(Ph.lime.shadow(.inner(color: Ph.shade.opacity(0.22), radius: 1.5, y: 2)))
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if item == .tijd && timerRunning {
                            Circle().fill(Ph.isDark ? Ph.lime : Ph.late).frame(width: 7, height: 7)
                                .overlay(Circle().stroke(Ph.paper, lineWidth: 2))
                                .padding(.top, 6).padding(.trailing, 14)
                                .accessibilityLabel("Tijd loopt")
                        }
                    }
                    .contentShape(PhRect())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 7)
        .padding(.bottom, 4)
        .background {
            PhRect().fill(Ph.paper.shadow(.drop(color: Ph.shade.opacity(0.05), radius: 7, y: -4)))
                .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) { PhRect().fill(Ph.rule).frame(height: 2) }
    }
}

/// Liggend: de tabbalk als smalle strook links, alleen iconen, met een inktlijn rechts.
struct PhTabRail: View {
    @Binding var tab: PhTab
    let timerRunning: Bool

    var body: some View {
        VStack(spacing: 10) {
            ForEach(PhTab.allCases, id: \.self) { item in
                let on = item == tab
                Button {
                    guard item != tab else { return }
                    PhFold.foldAway()
                    tab = item
                } label: {
                    Image(systemName: item.symbol)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(on ? Ph.onChosen : Ph.ink2)
                        .frame(width: 44, height: 44)
                        // Glas: elk onderdeel een eigen glazen rondje (geen staande kolom: niets is smaller dan een rondje).
                        .background { if on { PhChosen() } else if Ph.isGlas { PhGlass(lifted: false) } }
                        .overlay(alignment: .topTrailing) {
                            if item == .tijd && timerRunning {
                                Circle().fill(Ph.isDark ? Ph.lime : Ph.late).frame(width: 7, height: 7)
                                    .overlay(Circle().stroke(Ph.paper, lineWidth: 2))
                                    .padding(4)
                                    .accessibilityLabel("Tijd loopt")
                            }
                        }
                        .contentShape(PhRect())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            if Ph.isGlas {
                Button { PhoneNavigation.shared.searching = true } label: { Image(systemName: "magnifyingglass") }
                    .buttonStyle(PhIconButtonStyle(size: 44))
                    .accessibilityLabel("Zoeken")
            }
        }
        .frame(width: Ph.isGlas ? 56 : 58)
        .padding(.horizontal, Ph.isGlas ? 6 : 0)
        .frame(maxHeight: .infinity)
        .background(Ph.isGlas ? Color.clear : Ph.paper, ignoresSafeAreaEdges: .all)
        .overlay(alignment: .trailing) { PhRect().fill(Ph.rule).frame(width: 2).ignoresSafeArea() }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: tab)
        // Liggend klapt het hele scherm weg (er is geen tabbalk onderin).
        .onAppear { PhFold.tabBarTop = nil }
    }
}

/// Nieuwe kaart in een kolom (plus in de kolomkop) met `#klant` voor een label.
struct QuickAddSheet: View {
    let column: BoardColumn
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nieuwe kaart in \(column.title)")
                .thingsFont(.listTitle)
                .foregroundStyle(ThingsColor.textPrimary)
            TextField(Ph.hint("Titel — #klant voor een label"), text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit(add)
            HStack {
                Button("Annuleer") { dismiss() }
                Spacer()
                Button("Voeg toe", action: add)
                    .buttonStyle(.borderedProminent)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .presentationDetents([.height(190)])
        .onAppear { focused = true }
    }

    private func add() {
        guard BoardService.addQuickEntry(text, column: column, in: context) != nil else { return }
        appState.showToast("Toegevoegd aan \(column.title)")
        dismiss()
    }
}

/// Het blad Verbetering met de screenshot van het moment dat je erop tikte.
struct FeedbackStart: Identifiable {
    let id = UUID()
    let screenshot: CapturedScreen
}
