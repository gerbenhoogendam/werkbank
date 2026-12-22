import AppKit
import SwiftData
import SwiftUI
import WerkbankCore

/// De tijdlijn (⌘6) over het hele venster, naar het ontwerp "Werkbank tijdlijn": kop, sessies van langer dan tien
/// minuten als kaarten, de banen van de dag (horizontaal of rechtop, te zoomen tot op de minuut) en wat er op het
/// gekozen tijdstip voor stond.
struct TimelineWindow: View {
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    @AppStorage(SettingsKey.timelineHiddenApps) private var hiddenApps = ""
    @AppStorage("timeline.vertical") private var vertical = false
    /// Appgebruik opengeklapt: een rij per app (de zes meest gebruikte, met Meer alle).
    @AppStorage("timeline.apps") private var appsOpen = false
    @State private var allApps = false
    /// De categorie die rechts open staat (een baan aangeklikt), met de tijdlijn en lijst van alleen die activiteiten.
    @State private var openLane: TimelineLane?
    @State private var date = TimelineStore.testDay ?? Calendar.current.startOfDay(for: .now)
    @State private var model = TimelineModel(from: .now, to: .now.addingTimeInterval(3600))
    /// Wat in de banen aangeklikt is: de kaarten eronder tonen dat in plaats van wat er op het tijdstip was.
    @State private var selection: TimelineItem?
    @State private var hitMap = TimelineHitMap()
    /// Zoeken in alle opgenomen dagen: de treffers staan rechts.
    @State private var query = ""
    @State private var hits: [TimelineSearchHit] = []
    @State private var searching = false
    @State private var searchOpen = false
    @FocusState private var searchFocused: Bool
    /// Een treffer op een andere dag: daarheen zodra die dag opgebouwd is.
    @State private var jump: Date?
    @State private var viewport = TimelineViewport()
    @State private var revision = 0
    private let store = TimelineStore.shared

    /// Het gekozen tijdstip (de oranje lijn). Staat bij de zoomstand en niet hier: wie het toont (de lijn, de kaarten
    /// eronder, de schuif) leest het zelf, zodat door de tijd gaan niet het hele venster opnieuw opbouwt. Lees het
    /// hier dus alleen in handelingen, niet in `body`.
    private var playhead: Date {
        get { viewport.playhead }
        nonmutating set { viewport.playhead = newValue }
    }

    var body: some View {
        VStack(spacing: 12) {
            header
            sessionCards
            if vertical {
                HStack(spacing: 12) {
                    panel
                    // Rechtop neemt een open categorie (of zoeken) de plek van de kaarten van het tijdstip in.
                    if !query.isEmpty {
                        searchColumn
                    } else if let openLane {
                        categoryColumn(openLane)
                    } else {
                        detailCards.frame(width: 420)
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 12) {
                        // Met de apps open krijgen de banen de ruimte (en scrollen ze), de kaarten onderaan houden 150.
                        panel.layoutPriority(appsOpen ? 1 : 0)
                        detailCards.frame(minHeight: appsOpen ? 150 : nil, maxHeight: .infinity, alignment: .top)
                    }
                    if !query.isEmpty {
                        searchColumn
                    } else if let openLane {
                        categoryColumn(openLane)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            WindowGradientView(gradient: WindowGradient.current).ignoresSafeArea()
        }
        .onAppear {
            AddressBookStore.shared.loadIfNeeded()
            rebuild(resetPlayhead: true)
            // Daarna: een gevraagde dag (of tijdstip) bouwt zelf opnieuw op.
            openRequestedDate()
            viewport.startMonitor()
        }
        .onChange(of: store.requestedDate) { openRequestedDate() }
        .onDisappear { viewport.stopMonitor() }
        .onChange(of: appsOpen, initial: true) { viewport.listScrolls = appsOpen }
        .onChange(of: date) { rebuild(resetPlayhead: true) }
        .onChange(of: hiddenApps) { rebuild(resetPlayhead: false) }
        .onChange(of: PhoneCallHistory.shared.revision) { rebuild(resetPlayhead: false) }
        .task(id: query) { await search() }
        // Vandaag groeit terwijl je kijkt.
        .onChange(of: store.today) { if Calendar.current.isDateInToday(date) { rebuild(resetPlayhead: false) } }
        .onChange(of: AddressBookStore.shared.version) { rebuild(resetPlayhead: false) }
        // De kleur van een app komt uit zijn icoon, even na de eerste keer dat hij in beeld is.
        .onChange(of: TimelineAppTints.shared.revision) { rebuild(resetPlayhead: false) }
        // De beeldmeter gaat zo door de tijd (`-frameMeterAlleen tijdlijn`).
        .onReceive(NotificationCenter.default.publisher(for: FrameMeter.timelineTime)) { note in
            if let fraction = note.object as? Double {
                scrub(model.from.addingTimeInterval(model.to.timeIntervalSince(model.from) * fraction))
            }
        }
    }

    private func rebuild(resetPlayhead: Bool) {
        revision += 1
        let selected = model.start(of: selection)
        model = TimelineModel.build(day: store.day(date), date: date, context: context, revision: revision)
        viewport.day = model.from...model.to
        viewport.workday = model.workday
        // Een andere dag, of het aangeklikte staat er niet meer op dezelfde plek: niets meer aangeklikt.
        if resetPlayhead || model.start(of: selection) != selected { selection = nil }
        guard resetPlayhead else { return }
        // Vandaag: nu; een andere dag: het begin van de eerste sessie (of van de eerste activiteit).
        var start = Calendar.current.isDateInToday(date) ? Date.now
            : model.cards.first.map { $0.start.addingTimeInterval(60) } ?? model.windows.first?.start ?? model.from
        // Testmodus: `-tijdlijnTijd 09:14` kiest dat tijdstip, `-tijdlijnZoom 15` zoveel minuten in beeld.
        if TestMode.isOn, let clock = UserDefaults.standard.string(forKey: "tijdlijnTijd") {
            let parts = clock.split(separator: ":").compactMap { Double($0) }
            if parts.count == 2 { start = date.addingTimeInterval(parts[0] * 3600 + parts[1] * 60) }
        }
        if let jump {
            start = jump
            self.jump = nil
        }
        if TestMode.isOn, UserDefaults.standard.integer(forKey: "tijdlijnZoom") > 0 {
            viewport.span = TimeInterval(UserDefaults.standard.integer(forKey: "tijdlijnZoom") * 60)
        }
        // Testmodus: `-tijdlijnKolom gekopieerd` opent de kolom van die baan (de naam van de baan, in kleine letters).
        if TestMode.isOn, let name = UserDefaults.standard.string(forKey: "tijdlijnKolom") {
            openLane = [TimelineLane.windows, .teamViewer, .calls, .clips, .agenda, .written].first { $0.title.lowercased() == name }
        }
        playhead = min(max(start, model.from), model.to.addingTimeInterval(-60))
        viewport.center = playhead
        // Niet verder ingezoomd dan de werkdag: de werkdag (8 tot 18 uur) in beeld; valt het tijdstip daarbuiten, dan
        // de hele dag.
        if (viewport.span ?? .infinity) > model.workday.upperBound.timeIntervalSince(model.workday.lowerBound) - 1 {
            if model.workday.contains(playhead) { viewport.showWorkday() } else { viewport.span = nil }
        }
    }

    /// Vanuit Tijd schrijven: de dag van de voorstellen.
    /// Uit het gewone zoeken ook een tijdstip: daarheen zodra de dag opgebouwd is (dezelfde dag: meteen).
    private func openRequestedDate() {
        guard let requested = store.requestedDate else { return }
        store.requestedDate = nil
        let day = Calendar.current.startOfDay(for: requested)
        jump = store.requestedTime
        store.requestedTime = nil
        if day != date {
            date = day
        } else if jump != nil {
            rebuild(resetPlayhead: true)
        }
    }

    private func write(_ proposals: [TimelineProposal]) {
        let count = TimelineWriter.write(proposals, context: context)
        if count > 0 { appState.announce(TimelineWriter.message(written: count)) }
        rebuild(resetPlayhead: false)
    }

    private func skip(_ proposal: TimelineProposal) {
        TimelineWriter.skip([proposal], on: date)
        rebuild(resetPlayhead: false)
    }

    /// Naar nu: een andere dag springt naar vandaag, ingezoomd glijdt wat in beeld is naar nu.
    private func goToNow() {
        guard Calendar.current.isDateInToday(date) else {
            date = Calendar.current.startOfDay(for: .now)
            return
        }
        playhead = min(max(Date.now, model.from), model.to)
        // Staat nu al in beeld op de werkdag, dan blijft de werkdag staan.
        if viewport.showsWorkday, viewport.visible.contains(playhead) { return }
        viewport.fly(to: playhead)
    }

    private func pick(_ time: Date) {
        selection = nil
        playhead = min(max(time, model.from), model.to)
        if !viewport.visible.contains(playhead) { viewport.center = playhead }
    }

    /// Boven de banen door de tijd: de kaarten volgen weer het tijdstip.
    private func scrub(_ time: Date) {
        if selection != nil { selection = nil }
        playhead = time
    }

    /// Een onderdeel in de banen aangeklikt (nogmaals of ernaast: niets meer).
    private func select(_ item: TimelineItem?) {
        selection = item == selection ? nil : item
    }

    private var searchColumn: some View {
        TimelineSearchColumn(hits: hits, searching: searching, onPick: open) { query = "" }
            .transition(.move(edge: .trailing).combined(with: .opacity))
    }

    /// Alle dagen doorzoeken (even wachten tot er niet meer getypt wordt), met de gesprekken van de iPhone erbij.
    private func search() async {
        guard !Timeline.searchWords(query).isEmpty else {
            hits = []
            return
        }
        searching = true
        defer { searching = false }
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        let found = await store.search(query)
        guard !Task.isCancelled else { return }
        hits = found
    }

    /// Een treffer: naar zijn dag en tijdstip, ingezoomd tot het in beeld is.
    private func open(_ hit: TimelineSearchHit) {
        let time = hit.start.addingTimeInterval(1)
        if Calendar.current.isDate(hit.day, inSameDayAs: date) {
            pick(time)
            viewport.fly(to: playhead)
        } else {
            jump = time
            date = Calendar.current.startOfDay(for: hit.day)
        }
    }

    private func categoryColumn(_ lane: TimelineLane) -> some View {
        TimelineCategoryColumn(lane: lane, model: model, viewport: viewport, onPick: pick) { toggle(lane) }
            .transition(.move(edge: .trailing).combined(with: .opacity))
    }

    /// Een categorie openen of sluiten; Appgebruik klapt daarbij ook zijn apps open of dicht.
    private func toggle(_ lane: TimelineLane) {
        withAnimation(.spring(duration: 0.3)) {
            openLane = openLane == lane ? nil : lane
            if lane == .windows { appsOpen = openLane == .windows }
        }
    }

    // MARK: Kop

    /// De kop. Past hij niet op één regel (een smal venster), dan de krappe: de datum kort, zoeken als rond knopje tot
    /// je erin zoekt (dan wijken de cijfers), en alles schrijven als ronde knop.
    private var header: some View {
        ViewThatFits(in: .horizontal) {
            headerRow(compact: false)
            headerRow(compact: true)
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .background {
            Button("") { openSearch() }
                .keyboardShortcut("f")
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .onChange(of: searchFocused) { _, focused in if !focused { searchOpen = false } }
    }

    /// Krappe kop: het zoekveld is opengevouwen.
    private var searchUnfolded: Bool { searchOpen || !query.isEmpty }
    private var searchActive: Bool { searchFocused || !query.isEmpty }

    /// Zoeken (klik of ⌘F). De cursor een tel later: dichtgevouwen (krappe kop) staat het veld uit, en dan kan het hem
    /// niet krijgen.
    private func openSearch() {
        searchOpen = true
        Task { searchFocused = true }
    }

    private func headerRow(compact: Bool) -> some View {
        HStack(spacing: 14) {
            Text("Tijdlijn")
                .font(.werk(size: 34, weight: .bold))
                .tracking(-1.2)
                .foregroundStyle(ThingsColor.textPrimary)
                .fixedSize()
            HStack(spacing: 4) {
                dayButton("chevron.left", label: "Vorige dag", step: -1)
                Text(compact ? DutchDate.weekdayAndDay(date) : TimelineFormat.day(date))
                    .font(.werk(size: 13, weight: .semibold))
                    .foregroundStyle(ThingsColor.textPrimary)
                    .fixedSize()
                    .padding(.horizontal, 6)
                dayButton("chevron.right", label: "Volgende dag", step: 1)
                    .disabled(Calendar.current.isDateInToday(date))
            }
            .padding(3)
            .abGlass(Capsule())
            .padding(.leading, 8)
            HStack(spacing: 6) {
                orientationButton(vertical: false, symbol: "text.alignleft", label: "Horizontaal")
                orientationButton(vertical: true, symbol: "chart.bar", label: "Verticaal")
            }
            searchField(compact: compact)
            Spacer(minLength: 0)
            if !TestMode.isOn {
                if !store.hasWindowNames {
                    ABGlassButton(title: "Vensternamen", leading: "macwindow") { store.askWindowNames() }
                }
                if !store.canReadClipboard {
                    ABGlassButton(title: "Klembord", leading: "doc.on.clipboard") { store.askClipboard() }
                }
                if !store.canReadCallers, TimelineStore.hasSoftphone {
                    ABGlassButton(title: "Bellers", leading: "phone") { store.askCallers() }
                }
            }
            if !(compact && searchUnfolded) {
                HStack(alignment: .firstTextBaseline, spacing: compact ? 14 : 22) {
                    stat("Op de Mac", TimelineFormat.duration(model.onMac))
                    stat("Invoer", TimelineFormat.duration(model.input))
                    stat("Geschreven", Billing.formatHours(model.writtenHours) + " u")
                    if !model.proposals.isEmpty {
                        stat("Voorgesteld", Billing.formatHours(model.proposedHours) + " u", color: Color.fieldLabel)
                    }
                }
                .padding(.trailing, 8)
            }
            if !model.proposals.isEmpty {
                if compact {
                    TimelineWriteButton(help: "Alles schrijven") { write(model.proposals) }
                } else {
                    ABGlassButton(title: "Alles schrijven") { write(model.proposals) }
                }
            }
            ABRoundButton(systemImage: "xmark", help: "Sluiten (esc)") { WindowViews.shared.timeline = nil }
        }
    }

    /// Zoeken in alles wat er vastligt (⌘F); Esc wist. Krap: een rond knopje tot je erin zoekt.
    private func searchField(compact: Bool) -> some View {
        let folded = compact && !searchUnfolded
        return HStack(spacing: folded ? 0 : 7) {
            Image(systemName: "magnifyingglass")
                .font(.werk(size: 13, weight: .semibold))
                .foregroundStyle(searchActive ? ThingsColor.accent : ThingsColor.textSecondary)
            TextField("", text: $query)
                .textFieldStyle(.plain)
                .font(.werk(size: 13, weight: .medium))
                .foregroundStyle(ThingsColor.textPrimary)
                .focused($searchFocused)
                .onKeyPress(.escape) {
                    query = ""
                    searchFocused = false
                    return .handled
                }
                .accessibilityLabel("Zoeken in de tijdlijn")
                // Dichtgevouwen staat het uit: anders krijgt het bij het openen van de tijdlijn vanzelf de cursor.
                .disabled(folded)
                .frame(width: folded ? 0 : nil)
                .opacity(folded ? 0 : 1)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.werk(size: 13))
                        .foregroundStyle(ThingsColor.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Wissen")
            }
        }
        .padding(.horizontal, folded ? 0 : 12)
        .frame(width: folded ? 34 : compact ? 190 : searchActive ? 260 : 190, height: 34)
        .abGlass(Capsule())
        .contentShape(Capsule())
        .onTapGesture { openSearch() }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: searchFocused)
        // De plek van het brede veld is altijd vrij: groeide de kop bij zoeken, dan sprong hij in een net passend venster
        // naar de krappe, en verloor het veld de cursor.
        .frame(width: compact ? nil : 260, alignment: .leading)
    }

    private func dayButton(_ symbol: String, label: String, step: Int) -> some View {
        Button {
            date = Calendar.current.date(byAdding: .day, value: step, to: date) ?? date
        } label: {
            Image(systemName: symbol)
                .font(.werk(size: 12, weight: .bold))
                .foregroundStyle(ThingsColor.textPrimary)
                .frame(width: 32, height: 32)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }

    private func orientationButton(vertical on: Bool, symbol: String, label: String) -> some View {
        let chosen = vertical == on
        return Button { withAnimation(.spring(duration: 0.3)) { vertical = on } } label: {
            Image(systemName: symbol)
                .font(.werk(size: 13, weight: .semibold))
                .foregroundStyle(chosen ? ThingsColor.onAccent : ThingsColor.textPrimary)
                .frame(width: 34, height: 34)
                .background {
                    if chosen {
                        Circle().fill(ThingsColor.accent).shadow(color: ThingsColor.accent.opacity(0.35), radius: 4, y: 2)
                    }
                }
                .modifier(OptionalGlass(on: !chosen))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }

    private func stat(_ label: String, _ value: String, color: Color = ThingsColor.textPrimary) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            ABLabel(label)
            Text(value).font(.werk(size: 17, weight: .semibold)).foregroundStyle(color)
        }
        // Nooit per letter afbreken als het krap wordt.
        .fixedSize()
    }

    // MARK: Kaarten

    @ViewBuilder private var sessionCards: some View {
        if !model.cards.isEmpty {
            TimelineSessionCards(cards: model.cards, viewport: viewport) { card in
                selection = nil
                playhead = card.start.addingTimeInterval(60)
                viewport.center = card.start.addingTimeInterval(card.end.timeIntervalSince(card.start) / 2)
            } onWrite: { card in
                write([TimelineProposal(card: card)])
            }
        }
    }

    private var detailCards: some View {
        TimelineDetailCards(model: model, selection: selection, vertical: vertical, viewport: viewport,
                            onWrite: write, onSkip: skip)
    }

    // MARK: Banen

    private var lanes: [TimelineLane] {
        var lanes: [TimelineLane] = [.windows]
        if appsOpen {
            // Rechtop is er geen ruimte voor meer dan zes kolommen.
            let apps = allApps && !vertical ? model.apps : Array(model.apps.prefix(6))
            lanes += apps.map { .app($0.name) }
            if !vertical, model.apps.count > 6 { lanes.append(.more) }
        }
        lanes.append(.teamViewer)
        if !model.calls.isEmpty { lanes.append(.calls) }
        return lanes + [.clips, .agenda, .written]
    }

    /// De naam voor een baan: aanklikken opent rechts die categorie (Appgebruik klapt ook zijn apps open); Meer toont
    /// alle apps.
    @ViewBuilder private func laneLabel(_ lane: TimelineLane) -> some View {
        switch lane {
        case .app(let name):
            let usage = model.apps.first { $0.name == name }
            laneButton(lane, help: name + " · " + TimelineFormat.duration(usage?.total ?? 0)) {
                HStack(spacing: 6) {
                    TimelineAppIcon(name: name, bundleID: usage?.bundleID ?? "")
                    // Rechtop zijn de kolommen te smal voor de naam: alleen het icoon.
                    if !vertical {
                        Text(name)
                            .font(.werk(size: 12, weight: .semibold))
                            .foregroundStyle(ThingsColor.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.leading, 4)
            .contextMenu {
                Button("Verbergen in de tijdlijn") {
                    hiddenApps = (TimelineModel.hiddenApps(hiddenApps) + [name]).joined(separator: "\n")
                    appState.announce(name + " verborgen")
                }
            }
        case .more:
            let label = allApps ? "Minder" : "\(model.apps.count - 6) meer"
            Button { withAnimation(.spring(duration: 0.3)) { allApps.toggle() } } label: {
                Text(label)
                    .font(.werk(size: 11.5, weight: .semibold))
                    .foregroundStyle(ThingsColor.textSecondary)
                    .padding(.horizontal, 9)
                    .frame(height: 20)
                    .background(Capsule().fill(ThingsColor.textPrimary.opacity(0.06)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.leading, 4)
            .accessibilityLabel(label)
        default:
            laneButton(lane, help: lane.title) {
                HStack(spacing: 4) {
                    ABLabel(lane.title).lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.werk(size: 9, weight: .bold))
                        .foregroundStyle(Color.fieldLabel)
                        .rotationEffect(.degrees(lane == .windows && appsOpen ? 90 : 0))
                }
            }
        }
    }

    /// Een baannaam als knop; de open categorie staat in een oranje waas.
    private func laneButton(_ lane: TimelineLane, help: String, @ViewBuilder label: () -> some View) -> some View {
        Button { toggle(lane) } label: {
            label()
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background { if openLane == lane { Capsule().fill(ThingsColor.accent.opacity(0.14)) } }
                .padding(.horizontal, -7)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var panel: some View {
        VStack(spacing: 6) {
            TimelineLaneArea(model: model, lanes: lanes, vertical: vertical, appsOpen: appsOpen, labelWidth: labelWidth,
                             viewport: viewport, hitMap: hitMap, selection: selection, onScrub: scrub, onSelect: select) { lane in
                laneLabel(lane)
            }
            bottomBar
        }
        .padding(EdgeInsets(top: 12, leading: 18, bottom: 10, trailing: 18))
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(ThingsColor.cardBackground.opacity(0.62)))
    }

    /// De kolom met de namen voor de banen; met de apps open breder, voor de naam van een app naast zijn icoon.
    private var labelWidth: CGFloat { appsOpen && !vertical ? 132 : 96 }

    static func widths(_ weights: [CGFloat], total: CGFloat) -> [CGFloat] {
        let sum = weights.reduce(0, +)
        return weights.map { max(0, total * $0 / max(sum, 1)) }
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            ABLabel("Tijdstip").frame(width: vertical ? nil : labelWidth, alignment: .leading)
            TimelineTimeSlider(viewport: viewport, from: model.from, to: model.to, onPick: pick)
            HStack(spacing: 12) {
                legend("Open", input: false)
                legend("Invoer", input: true)
            }
            .padding(.trailing, 6)
            ABRoundButton(systemImage: "scope", size: 34, help: "Naar nu", action: goToNow)
                .accessibilityLabel("Naar nu")
            TimelineZoomControls(viewport: viewport, workday: model.workday)
        }
    }

    private func legend(_ title: String, input: Bool) -> some View {
        let tint = TimelineTint.legend
        return HStack(spacing: 6) {
            ZStack {
                Capsule().fill(tint.bg.opacity(0.45))
                if input { Capsule().fill(tint.fg.opacity(0.28)).background(Capsule().fill(tint.bg)) }
            }
            .frame(width: 22, height: 10)
            Text(title).font(.werk(size: 12, weight: .semibold)).foregroundStyle(ThingsColor.textSecondary)
        }
    }
}

/// Wat er op het tijdstip voor stond (of wat in de banen aangeklikt is): het venster, zijn klembord en wat ervoor
/// geschreven of voorgesteld is. Een eigen weergave: alleen deze kaarten volgen het tijdstip, niet het hele venster.
private struct TimelineDetailCards: View {
    let model: TimelineModel
    let selection: TimelineItem?
    let vertical: Bool
    let viewport: TimelineViewport
    let onWrite: ([TimelineProposal]) -> Void
    let onSkip: (TimelineProposal) -> Void

    private var playhead: Date { viewport.playhead }

    var body: some View {
        if vertical {
            VStack(spacing: 12) {
                firstCard
                clipsCard.frame(maxHeight: .infinity, alignment: .top)
                writtenCard
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                firstCard
                clipsCard
                writtenCard
            }
        }
    }

    /// Het venster van de kaarten: een aangeklikt venster (of app), anders dat op het tijdstip.
    private var focusWindow: TimelineBlock? {
        if case .block(let lane, _) = selection, lane == .windows || lane.isApp, let block = model.block(selection) { return block }
        return model.window(at: playhead)
    }

    /// Links: een aangeklikte sessie, gesprek of afspraak; anders het venster (aangeklikt of op het tijdstip). Geschreven
    /// en voorstellen staan rechts, iets gekopieerds in het midden.
    @ViewBuilder private var firstCard: some View {
        let block = model.block(selection)
        let duration = block.map { TimelineFormat.duration($0.end.timeIntervalSince($0.start)) } ?? ""
        switch selection {
        case .block(.teamViewer, _) where block != nil:
            blockCard(block, kind: "TeamViewer", symbol: "desktopcomputer", line: duration, chip: true)
        case .block(.calls, _) where block != nil:
            blockCard(block, kind: "Gesprek", symbol: "phone.fill",
                      line: [block?.app == "Bellen" ? "" : block?.app ?? "", duration].filter { !$0.isEmpty }.joined(separator: " · "),
                      chip: true)
        case .block(.agenda, _) where block != nil:
            blockCard(block, kind: "Afspraak", symbol: "calendar",
                      line: [block?.app ?? "", duration].filter { !$0.isEmpty }.joined(separator: " · "),
                      chip: block?.client != nil)
        default:
            let window = focusWindow
            blockCard(window, kind: "Venster", line: window.flatMap { window in
                window.away ? nil : window.app + " · open " + TimelineFormat.duration(window.end.timeIntervalSince(window.start))
                    + " · invoer " + TimelineFormat.duration(window.inputDuration)
            }, chip: true)
        }
    }

    private func blockCard(_ window: TimelineBlock?, kind: String, symbol: String? = nil, line: String?, chip: Bool) -> some View {
        // Zoals op de baan: een venster in de kleur van zijn app (met het icoon), de rest in die van de klant.
        let tint = window?.tint ?? .none
        return VStack(alignment: .leading, spacing: 10) {
            ABLabel(kind + " · " + (window.map { TimelineFormat.range($0.start, $0.end) } ?? "–"))
            HStack(spacing: 12) {
                Group {
                    if let symbol {
                        Image(systemName: symbol).font(.werk(size: 16, weight: .semibold))
                    } else if let window, !window.bundleID.isEmpty {
                        TimelineAppIcon(name: window.app, bundleID: window.bundleID, size: 30)
                    } else {
                        Text(window.map { String($0.app.prefix(1)) } ?? "").font(.werk(size: 17, weight: .bold))
                    }
                }
                .foregroundStyle(tint.fg)
                .frame(width: 42, height: 42)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.bg))
                VStack(alignment: .leading, spacing: 2) {
                    Text(window.map { $0.title.isEmpty ? ($0.app.isEmpty ? $0.label : $0.app) : $0.title } ?? "Buiten werktijd")
                        .font(.werk(size: vertical ? 17 : 18, weight: .bold))
                        .tracking(-0.3)
                        .foregroundStyle(ThingsColor.textPrimary)
                        .lineLimit(2)
                        .textSelection(.enabled)
                    if let line, !line.isEmpty {
                        Text(line)
                            .font(.werk(size: 13))
                            .foregroundStyle(ThingsColor.textSecondary)
                            .lineLimit(1)
                    }
                }
                if vertical {
                    Spacer(minLength: 0)
                    if chip { clientChip(window) }
                }
            }
            if !vertical, chip { clientChip(window) }
        }
        .padding(EdgeInsets(top: 16, leading: 20, bottom: 16, trailing: 20))
        .frame(maxWidth: .infinity, maxHeight: vertical ? nil : .infinity, alignment: .topLeading)
        .timelineCard()
    }

    @ViewBuilder private func clientChip(_ window: TimelineBlock?) -> some View {
        if let window, !window.away {
            let tint = TimelineTint.colors(window.client)
            Text(window.client ?? "Geen klant")
                .font(.werk(size: 12.5, weight: .semibold))
                .foregroundStyle(tint.fg)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(Capsule().fill(tint.bg))
                .help(window.via.isEmpty ? "" : "via " + window.via)
        }
    }

    @ViewBuilder private var clipsCard: some View {
        if case .clip(let index) = selection, model.clips.indices.contains(index) {
            clipCard(model.clips[index])
        } else {
            windowClipsCard
        }
    }

    /// Eén aangeklikt stuk klembord, helemaal (te selecteren).
    private func clipCard(_ clip: TimelineClip) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ABLabel("Gekopieerd · " + TimelineFormat.time(clip.time))
            ScrollView {
                Text(clip.concealed ? "•••••••• verborgen" : clip.text ?? "•••••••• niet gelezen")
                    .font(.werk(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(ThingsColor.textPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
            Text([clip.app, clip.title].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.werk(size: 12.5))
                .foregroundStyle(ThingsColor.textSecondary)
                .lineLimit(1)
        }
        .padding(EdgeInsets(top: 16, leading: 20, bottom: 16, trailing: 20))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .timelineCard()
    }

    private var windowClipsCard: some View {
        let window = focusWindow
        let here = window.map { block in model.clips.filter { block.contains($0.time) } } ?? []
        return VStack(alignment: .leading, spacing: 10) {
            ABLabel("Klembord in dit venster")
            if here.isEmpty {
                Text("–").font(.werk(size: 13)).foregroundStyle(ThingsColor.textSecondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(here.enumerated()), id: \.offset) { _, clip in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(clip.concealed ? "•••••••• verborgen" : clip.text ?? "•••••••• niet gelezen")
                                .font(.werk(size: 13, weight: .medium, design: .monospaced))
                                .foregroundStyle(ThingsColor.textPrimary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(ThingsColor.backgroundSidebar))
                                .textSelection(.enabled)
                            Text("\(TimelineFormat.time(clip.time)) gekopieerd · " + ([clip.app, clip.title].filter { !$0.isEmpty }.joined(separator: " · ")))
                                .font(.werk(size: 12.5))
                                .foregroundStyle(ThingsColor.textSecondary)
                                .lineLimit(1)
                        }
                        .padding(.bottom, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .bottom) { Rectangle().fill(ThingsColor.separator).frame(height: 1) }
                    }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(EdgeInsets(top: 16, leading: 20, bottom: 16, trailing: 20))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .timelineCard()
    }

    /// Rechts (of onder): een aangeklikt voorstel of geschreven tijd; anders het voorstel op het tijdstip, of de
    /// tijdregel die er al staat.
    private var writtenCard: some View {
        let proposal: TimelineProposal?
        let entry: TimelineBlock?
        switch selection {
        case .proposal(let index) where model.proposals.indices.contains(index):
            proposal = model.proposals[index]
            entry = nil
        case .block(.written, _) where model.block(selection) != nil:
            proposal = nil
            entry = model.block(selection)
        default:
            proposal = model.proposals.first { $0.contains(playhead) }
            entry = proposal == nil ? model.written.last { $0.contains(playhead) } : nil
        }
        return VStack(alignment: .leading, spacing: 12) {
            if let proposal {
                ABLabel("Voorstel · " + TimelineFormat.range(proposal.start, proposal.end))
                clientLine(proposal.client, hours: Billing.formatHours(TimelineModel.hours(proposal)) + " u")
                Text(proposal.what)
                    .font(.werk(size: 14))
                    .foregroundStyle(ThingsColor.textPrimary)
                    .lineLimit(3)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(ThingsColor.backgroundSidebar))
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Spacer()
                    ABRoundButton(systemImage: "xmark", size: 40, help: "Overslaan") { onSkip(proposal) }
                    TimelineWriteButton { onWrite([proposal]) }
                }
            } else if let entry {
                ABLabel("Geschreven · " + TimelineFormat.range(entry.start, entry.end))
                clientLine(entry.client, hours: entry.label)
                Text(entry.detail)
                    .font(.werk(size: 14))
                    .foregroundStyle(ThingsColor.textSecondary)
                    .lineLimit(3)
                    .textSelection(.enabled)
            } else {
                ABLabel("Voorstel")
                Text("–").font(.werk(size: 14)).foregroundStyle(ThingsColor.textSecondary)
            }
        }
        .padding(EdgeInsets(top: 16, leading: 20, bottom: 16, trailing: 20))
        .frame(maxWidth: .infinity, maxHeight: vertical ? nil : .infinity, alignment: .topLeading)
        .background {
            // Een voorstel is de kaart waar iets te doen is: wit met schaduw. Anders als de kaarten ernaast.
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(ThingsColor.cardBackground.opacity(proposal == nil ? 0.78 : 1))
                .shadow(color: .black.opacity(proposal == nil ? 0 : 0.05), radius: 10, y: 4)
        }
    }

    private func clientLine(_ client: String?, hours: String) -> some View {
        let tint = TimelineTint.colors(client)
        return HStack(spacing: 10) {
            Text(String((client ?? "–").prefix(1)))
                .font(.werk(size: 12, weight: .bold))
                .foregroundStyle(tint.fg)
                .frame(width: 28, height: 28)
                .background(Circle().fill(tint.bg))
            Text(client ?? "Geen klant")
                .font(.werk(size: 17, weight: .bold))
                .foregroundStyle(ThingsColor.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 0)
            Text(hours)
                .font(.werk(size: 22, weight: .bold))
                .tracking(-0.5)
                .foregroundStyle(ThingsColor.textPrimary)
        }
    }
}

// MARK: - Onderdelen

enum TimelineLane: Hashable {
    case windows, teamViewer, calls, clips, agenda, written
    /// Onder Appgebruik: één app (bij een browser met de tabbladen), en de rij met Meer of Minder.
    case app(String), more

    var isApp: Bool { if case .app = self { true } else { false } }

    var title: String {
        switch self {
        case .windows: "Appgebruik"
        case .app(let name): name
        case .more: "Meer"
        case .teamViewer: "TeamViewer"
        case .calls: "Bellen"
        case .clips: "Gekopieerd"
        case .agenda: "Agenda"
        case .written: "Geschreven"
        }
    }

    /// Breedte rechtop, zoals op het ontwerp.
    var weight: CGFloat {
        switch self {
        case .windows: 2.4
        case .clips: 1.6
        case .agenda: 0.9
        default: 1
        }
    }

    /// Hoogte liggend: de rijen van de apps iets smaller.
    var height: CGFloat {
        switch self {
        case .app: 26
        case .more: 22
        default: TimelineLanes.thickness
        }
    }
}

private struct OptionalGlass: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.abGlass(Circle()) } else { content }
    }
}

private extension View {
    /// Een kaart van het ontwerp: wit op 78 %, ronding 22.
    func timelineCard() -> some View {
        background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(ThingsColor.cardBackground.opacity(0.78)))
    }
}

/// De sessies bovenaan; de kaart van het tijdstip heeft een oranje rand.
private struct TimelineSessionCards: View {
    let cards: [TimelineCard]
    let viewport: TimelineViewport
    let onPick: (TimelineCard) -> Void
    let onWrite: (TimelineCard) -> Void

    var body: some View {
        let playhead = viewport.playhead
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(cards) { card in
                    TimelineCardView(card: card, isOn: card.start <= playhead && playhead < card.end) {
                        onPick(card)
                    } onWrite: {
                        onWrite(card)
                    }
                    .equatable()
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 2)
        }
        .scrollIndicators(.never)
    }
}

/// De banen met hun namen, de uren erboven en de lijnen van het tijdstip en van nu. De zoomstand en het tijdstip worden
/// gelezen door wat ze toont (`TimelineZoomedLanes`, `TimelineRuler`, `TimelineLines`): zoomen tekent zo alleen de banen
/// en de uren opnieuw, door de tijd gaan alleen de lijn. Dit geheel (met de namen) blijft dan staan.
private struct TimelineLaneArea<Label: View>: View {
    let model: TimelineModel
    let lanes: [TimelineLane]
    let vertical: Bool
    let appsOpen: Bool
    let labelWidth: CGFloat
    let viewport: TimelineViewport
    let hitMap: TimelineHitMap
    let selection: TimelineItem?
    let onScrub: (Date) -> Void
    let onSelect: (TimelineItem?) -> Void
    @ViewBuilder let label: (TimelineLane) -> Label

    var body: some View {
        if vertical { verticalLanes } else { horizontalLanes }
    }

    private var zoomed: some View {
        TimelineZoomedLanes(model: model, lanes: lanes, vertical: vertical, viewport: viewport, hitMap: hitMap,
                            selection: selection, onSelect: onSelect)
    }

    private var horizontalLanes: some View {
        let height = lanes.reduce(0) { $0 + $1.height } + CGFloat(max(lanes.count - 1, 0)) * 6
        let rows = HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(lanes, id: \.self) { lane in
                    label(lane).frame(height: lane.height)
                }
            }
            .frame(width: labelWidth, alignment: .leading)
            zoomed.frame(height: height)
        }
        return VStack(spacing: 6) {
            HStack(spacing: 12) {
                Color.clear.frame(width: labelWidth, height: 1)
                // Hier loop je door de tijd (de banen zelf zijn om aan te klikken); iets hoger dan de uren, om te raken.
                TimelineRuler(viewport: viewport, vertical: false, onPick: onScrub).frame(height: 26)
            }
            // Met de apps open scrollen de banen onder de uren door (de uren blijven staan).
            if appsOpen {
                // In een laag venster blijven er minstens een paar rijen staan (de kaarten onderaan geven dan toe).
                ScrollView(.vertical) { rows }
                    .frame(minHeight: min(height, 128), maxHeight: height)
                    .modifier(TimelineMoreBelow())
            } else {
                rows
            }
        }
        .overlay {
            TimelineLines(viewport: viewport, vertical: false).padding(.leading, labelWidth + 12)
        }
    }

    private var verticalLanes: some View {
        let weights = lanes.map(\.weight)
        return VStack(spacing: 6) {
            GeometryReader { geo in
                let widths = TimelineWindow.widths(weights, total: geo.size.width - 52 - CGFloat(lanes.count) * 6)
                HStack(spacing: 6) {
                    Color.clear.frame(width: 52)
                    ForEach(Array(lanes.enumerated()), id: \.element) { index, lane in
                        label(lane).frame(width: widths[index], alignment: .leading)
                    }
                }
            }
            .frame(height: 22)
            HStack(spacing: 6) {
                TimelineRuler(viewport: viewport, vertical: true, onPick: onScrub).frame(width: 52)
                zoomed
            }
            .overlay { TimelineLines(viewport: viewport, vertical: true) }
            .frame(maxHeight: .infinity)
        }
    }
}

/// Een verticale ScrollView die onderaan zacht uitloopt zolang er nog rijen onder de rand staan (zoals `MoreToTheRight`
/// in de agenda): een half afgesneden rij leest zo als "hier staat meer", niet als een fout.
private struct TimelineMoreBelow: ViewModifier {
    @State private var more = false

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentSize.height - geometry.containerSize.height - geometry.contentOffset.y > 1
                } action: { _, value in more = value }
                .mask {
                    VStack(spacing: 0) {
                        Rectangle()
                        if more {
                            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 22)
                        }
                    }
                }
        } else {
            content
        }
    }
}

/// De banen op de zoomstand van nu, met wat de muis aanwijst.
private struct TimelineZoomedLanes: View {
    let model: TimelineModel
    let lanes: [TimelineLane]
    let vertical: Bool
    let viewport: TimelineViewport
    let hitMap: TimelineHitMap
    let selection: TimelineItem?
    let onSelect: (TimelineItem?) -> Void

    var body: some View {
        let range = viewport.visible
        TimelineLanes(model: model, lanes: lanes, range: range, vertical: vertical, hitMap: hitMap, selection: selection)
            .equatable()
            .overlay {
                TimelineLaneHover(hitMap: hitMap, range: range, vertical: vertical, viewport: viewport, onSelect: onSelect)
            }
            .coordinateSpace(.named(TimelineHitMap.space))
    }
}

/// De uren langs de banen; hier loop je met de muis door de tijd.
private struct TimelineRuler: View {
    let viewport: TimelineViewport
    let vertical: Bool
    let onPick: (Date) -> Void

    var body: some View {
        let range = viewport.visible
        TimelineTicks(range: range, step: viewport.tickStep, vertical: vertical, ruler: true, playhead: viewport.playhead)
            .overlay {
                TimelineScrub(range: range, vertical: vertical, viewport: viewport, onPick: onPick)
                    .padding(.top, vertical ? 0 : -6)
            }
    }
}

/// De oranje lijn van het tijdstip en de donkere van nu, over de banen.
private struct TimelineLines: View {
    let viewport: TimelineViewport
    let vertical: Bool

    var body: some View {
        let range = viewport.visible
        ZStack {
            TimelinePlayhead(time: viewport.playhead, range: range, vertical: vertical)
            TimelineNow(range: range, vertical: vertical)
        }
    }
}

/// De schuif van het tijdstip, over de hele dag.
private struct TimelineTimeSlider: View {
    let viewport: TimelineViewport
    let from: Date
    let to: Date
    let onPick: (Date) -> Void

    var body: some View {
        let seconds = viewport.playhead.timeIntervalSince(from)
        Slider(value: Binding(get: { seconds }, set: { onPick(from.addingTimeInterval($0)) }),
               in: 0...max(60, to.timeIntervalSince(from) - 60))
            .tint(ThingsColor.accent)
            .controlSize(.small)
    }
}

/// De werkdag in beeld, en de zoomstand met zijn knoppen.
private struct TimelineZoomControls: View {
    let viewport: TimelineViewport
    let workday: ClosedRange<Date>

    var body: some View {
        // De werkdag in beeld (oranje als hij er staat), ook als er 's nachts of 's avonds iets vastligt.
        ABRoundButton(systemImage: "briefcase", size: 34,
                      color: viewport.showsWorkday ? ThingsColor.accent : ThingsColor.textPrimary,
                      help: "Werkdag " + TimelineFormat.range(workday.lowerBound, workday.upperBound)) {
            viewport.showWorkday()
        }
        .accessibilityLabel("Werkdag")
        HStack(spacing: 6) {
            ABRoundButton(systemImage: "minus", size: 34, help: "Uitzoomen (knijpen, ⌘ en scrollen)") {
                viewport.step(zoomIn: false, around: viewport.playhead)
            }
            .opacity(viewport.canZoomOut ? 1 : 0.4)
            Text(viewport.name)
                .font(.werk(size: 12.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ThingsColor.textPrimary)
                .frame(minWidth: 56)
            ABRoundButton(systemImage: "plus", size: 34, help: "Inzoomen (knijpen, ⌘ en scrollen)") {
                viewport.step(zoomIn: true, around: viewport.playhead)
            }
            .opacity(viewport.canZoomIn ? 1 : 0.4)
        }
    }
}

/// Een sessie bovenaan: wat, hoe lang, welke klant en of er al tijd voor geschreven is.
private struct TimelineCardView: View, Equatable {
    let card: TimelineCard
    let isOn: Bool
    let action: () -> Void
    /// Dubbelklik: een tijdregel van deze sessie in Tijd schrijven.
    let onWrite: () -> Void

    /// Door de tijd gaan verandert alleen bij welke kaart de rand staat: de andere kaarten blijven zoals ze zijn.
    static func == (lhs: TimelineCardView, rhs: TimelineCardView) -> Bool { lhs.card == rhs.card && lhs.isOn == rhs.isOn }

    var body: some View {
        let tint = TimelineTint.colors(card.client)
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 9) {
                Image(systemName: card.icon)
                    .font(.werk(size: 13, weight: .semibold))
                    .foregroundStyle(ThingsColor.textPrimary)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(ThingsColor.backgroundContent))
                VStack(alignment: .leading, spacing: 0) {
                    Text(card.name).font(.werk(size: 14, weight: .semibold)).foregroundStyle(ThingsColor.textPrimary)
                    Text(card.kind + " · " + TimelineFormat.range(card.start, card.end))
                        .font(.werk(size: 12)).foregroundStyle(ThingsColor.textSecondary)
                }
                .lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(TimelineFormat.duration(card.end.timeIntervalSince(card.start)))
                    .font(.werk(size: 22, weight: .bold))
                    .tracking(-0.6)
                    .foregroundStyle(ThingsColor.textPrimary)
                if let input = card.input {
                    Text(TimelineFormat.duration(input) + " invoer")
                        .font(.werk(size: 12.5, weight: .semibold))
                        .foregroundStyle(ThingsColor.textSecondary)
                }
            }
            HStack(spacing: 7) {
                Text(String((card.client ?? "–").prefix(1)))
                    .font(.werk(size: 10, weight: .bold))
                    .foregroundStyle(tint.fg)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(tint.bg))
                Text(card.client ?? "Geen klant")
                    .font(.werk(size: 12.5, weight: .semibold))
                    .foregroundStyle(ThingsColor.textPrimary)
                    .lineLimit(1)
            }
            Text(card.via.isEmpty ? " " : "via " + card.via)
                .font(.werk(size: 11.5))
                .foregroundStyle(ThingsColor.textSecondary)
                .lineLimit(1)
            let state = card.written.map { Billing.formatHours($0) + " u geschreven" } ?? "Niet geschreven"
            let color = card.written == nil ? Color.fieldLabel : TimelineTint.done
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(state).font(.werk(size: 12, weight: .semibold)).foregroundStyle(color)
            }
        }
        .padding(EdgeInsets(top: 14, leading: 14, bottom: 12, trailing: 14))
        .frame(width: 196, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(ThingsColor.cardBackground.opacity(0.78))
                .shadow(color: .black.opacity(0.06), radius: 1, y: 1)
                .shadow(color: .black.opacity(0.06), radius: 7, y: 4)
        }
        .overlay {
            if isOn {
                RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(ThingsColor.accent, lineWidth: 2)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        // De klik werkt meteen (niet wachten of er een tweede komt); een dubbelklik schrijft daarnaast (zoals bij
        // de adressen in de mailmodus).
        .onTapGesture(perform: action)
        .simultaneousGesture(TapGesture(count: 2).onEnded { onWrite() })
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
        .accessibilityAction(named: "Schrijven") { onWrite() }
    }
}

/// Uren (of kwartieren, minuten) langs de tijdlijn.
struct TimelineTicks: View {
    let range: ClosedRange<Date>
    let step: TimeInterval
    let vertical: Bool
    /// Boven de banen: haardunne streepjes als op een liniaal, om te laten zien dat je hier door de tijd gaat.
    var ruler = false
    /// Het gekozen tijdstip: een uur dat onder zijn oranje etiket valt blijft weg (anders steekt het erachter uit).
    var playhead: Date?

    @Environment(\.displayScale) private var displayScale

    /// Kleine streepjes tussen twee tijden: telbaar (per 10 s, 30 s, 1 min, … tot een half uur).
    private static let minorSteps: [TimeInterval: TimeInterval] =
        [60: 10, 120: 30, 300: 60, 600: 120, 900: 300, 1800: 300, 3600: 900, 7200: 1800]

    var body: some View {
        GeometryReader { geo in
            let length = vertical ? geo.size.height : geo.size.width
            let span = range.upperBound.timeIntervalSince(range.lowerBound)
            // Vanaf middernacht geteld: een stap van twee of drie uur valt zo op 8, 10 en 12 uur (niet op 9, 11 en 13).
            let midnight = Calendar.current.startOfDay(for: range.lowerBound).timeIntervalSinceReferenceDate
            if ruler { scale(length: length, span: span, midnight: midnight) }
            let first = midnight + ((range.lowerBound.timeIntervalSinceReferenceDate - midnight) / step).rounded(.up) * step
            let times = stride(from: first, through: range.upperBound.timeIntervalSinceReferenceDate, by: step)
                .map { Date(timeIntervalSinceReferenceDate: $0) }
            let pill = playhead.map { $0.timeIntervalSince(range.lowerBound) / span * length }
            ForEach(times, id: \.self) { time in
                let offset = time.timeIntervalSince(range.lowerBound) / span * length
                // Binnen de randen: het eerste en laatste uur vallen niet half weg.
                let place = vertical ? min(max(offset, 7), geo.size.height - 7) : min(max(offset, 18), geo.size.width - 18)
                Text(TimelineFormat.time(time))
                    .font(.werk(size: 11, weight: .medium))
                    .foregroundStyle(ThingsColor.textSecondary)
                    .fixedSize()
                    .opacity(pill.map { abs($0 - place) < (vertical ? 18 : 42) } == true ? 0 : 1)
                    .position(x: vertical ? geo.size.width - 6 - 16 : place, y: vertical ? place : 9)
            }
        }
        .clipped()
    }

    /// Streepjes langs de rand naar de banen toe: lang bij een tijd, kort ertussen, één beeldpunt dik.
    private func scale(length: CGFloat, span: TimeInterval, midnight: TimeInterval) -> some View {
        Canvas { context, size in
            guard span > 0 else { return }
            let minor = Self.minorSteps[step] ?? step / 4
            let perStep = Int((step / minor).rounded())
            let pixel = 1 / displayScale
            let begin = range.lowerBound.timeIntervalSinceReferenceDate
            var path = Path()
            let first = midnight + ((begin - midnight) / minor).rounded(.up) * minor
            for time in stride(from: first, through: range.upperBound.timeIntervalSinceReferenceDate, by: minor) {
                let offset = ((time - begin) / span * length * displayScale).rounded() / displayScale
                let tick: CGFloat = Int(((time - midnight) / minor).rounded()) % perStep == 0 ? 7 : 4
                path.addRect(vertical ? CGRect(x: size.width - tick, y: offset, width: tick, height: pixel)
                                      : CGRect(x: offset, y: size.height - tick, width: pixel, height: tick))
            }
            context.fill(path, with: .color(ThingsColor.textSecondary.opacity(0.45)))
        }
    }
}

/// Nu: een donkere lijn met "Nu" en de tijd, schuift mee met de klok. Alleen op vandaag (anders valt nu buiten de dag).
private struct TimelineNow: View {
    let range: ClosedRange<Date>
    let vertical: Bool

    var body: some View {
        SwiftUI.TimelineView(.periodic(from: .now, by: 5)) { _ in
            GeometryReader { geo in
                let now = Date.now
                let length = vertical ? geo.size.height : geo.size.width
                let fraction = now.timeIntervalSince(range.lowerBound) / range.upperBound.timeIntervalSince(range.lowerBound)
                if (0...1).contains(fraction) {
                    let offset = fraction * length
                    let pill = Text("Nu " + TimelineFormat.time(now))
                        .font(.werk(size: 11, weight: .bold))
                        .foregroundStyle(ThingsColor.cardBackground)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(ThingsColor.textPrimary))
                        .fixedSize()
                    // De lijn begint voorbij de uren (rechtop 52 breed, liggend 26 hoog): staat het tijdstip op nu, dan
                    // loopt hij niet door het oranje etiket.
                    Capsule().fill(ThingsColor.textPrimary)
                        .frame(width: vertical ? geo.size.width - 52 : 2, height: vertical ? 2 : geo.size.height - 26)
                        .position(x: vertical ? geo.size.width / 2 + 26 : offset,
                                  y: vertical ? offset : geo.size.height / 2 + 13)
                    // Onderaan (rechtop: rechts), zodat hij niet onder het oranje tijdstip valt.
                    pill.position(x: vertical ? geo.size.width - 44 : offset, y: vertical ? offset : geo.size.height - 9)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Het icoon van een app (uit het systeem), of de eerste letter als de app niet gevonden wordt.
struct TimelineAppIcon: View {
    let name: String
    let bundleID: String
    var size: CGFloat = 16
    @MainActor private static var cache: [String: NSImage?] = [:]

    var body: some View {
        if let image = Self.image(bundleID) {
            Image(nsImage: image).resizable().interpolation(.high).frame(width: size, height: size)
        } else {
            Text(String(name.prefix(1)))
                .font(.werk(size: size * 0.56, weight: .bold))
                .foregroundStyle(ThingsColor.textSecondary)
                .frame(width: size, height: size)
                .background(Circle().fill(ThingsColor.textPrimary.opacity(0.08)))
        }
    }

    @MainActor private static func image(_ id: String) -> NSImage? {
        guard !id.isEmpty else { return nil }
        if let known = cache[id] { return known }
        let found = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { NSWorkspace.shared.icon(forFile: $0.path) }
        cache[id] = found
        return found
    }
}

/// De oranje lijn met het tijdstip.
struct TimelinePlayhead: View {
    let time: Date
    let range: ClosedRange<Date>
    let vertical: Bool

    var body: some View {
        GeometryReader { geo in
            let length = vertical ? geo.size.height : geo.size.width
            let fraction = time.timeIntervalSince(range.lowerBound) / range.upperBound.timeIntervalSince(range.lowerBound)
            if (0...1).contains(fraction) {
                let offset = fraction * length
                ZStack(alignment: vertical ? .leading : .top) {
                    Capsule().fill(ThingsColor.accent)
                        .frame(width: vertical ? geo.size.width : 2, height: vertical ? 2 : geo.size.height)
                    Text(TimelineFormat.time(time))
                        .font(.werk(size: 11, weight: .semibold))
                        .foregroundStyle(ThingsColor.onAccent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(ThingsColor.accent))
                        .fixedSize()
                        .offset(y: vertical ? 0 : -2)
                }
                .frame(width: vertical ? geo.size.width : 60, height: vertical ? 22 : geo.size.height)
                .position(x: vertical ? geo.size.width / 2 : offset, y: vertical ? offset : geo.size.height / 2)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Muis over de uren boven de banen: het tijdstip loopt mee. Klikken en slepen ook. Knijpen en ⌘-scrollen zoomen hier
/// (`TimelineViewport`), rond de muis.
private struct TimelineScrub: View {
    let range: ClosedRange<Date>
    let vertical: Bool
    let viewport: TimelineViewport
    let onPick: (Date) -> Void

    var body: some View {
        GeometryReader { geo in
            let length = vertical ? geo.size.height : geo.size.width
            let pick: (CGPoint) -> Void = { point in
                let fraction = min(max((vertical ? point.y : point.x) / max(length, 1), 0), 1)
                viewport.hover = fraction
                viewport.length = length
                viewport.vertical = vertical
                let seconds = range.upperBound.timeIntervalSince(range.lowerBound) * fraction
                // Op hele minuten.
                let time = range.lowerBound.addingTimeInterval(seconds)
                onPick(Date(timeIntervalSinceReferenceDate: (time.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60))
            }
            Color.clear
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        (vertical ? NSCursor.resizeUpDown : .resizeLeftRight).set()
                        pick(point)
                    case .ended:
                        viewport.hover = nil
                        NSCursor.arrow.set()
                    }
                }
                .gesture(DragGesture(minimumDistance: 0).onChanged { pick($0.location) })
        }
    }
}

/// Over de banen: wat onder de muis ligt licht op en zijn tekst loopt door (zoals een taak op een kaart); klikken toont
/// het in de kaarten eronder. Knijpen en ⌘-scrollen zoomen ook hier, rond de muis (`TimelineViewport`).
private struct TimelineLaneHover: View {
    let hitMap: TimelineHitMap
    let range: ClosedRange<Date>
    let vertical: Bool
    let viewport: TimelineViewport
    let onSelect: (TimelineItem?) -> Void

    private struct Hovered {
        let hit: TimelineHit
        let lane: CGRect
    }

    @State private var hovered: Hovered?
    @State private var pointer: CGPoint?

    var body: some View {
        GeometryReader { geo in
            let length = vertical ? geo.size.height : geo.size.width
            Color.clear
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        pointer = point
                        viewport.hover = min(max((vertical ? point.y : point.x) / max(length, 1), 0), 1)
                        viewport.length = length
                        viewport.vertical = vertical
                        find(point)
                    case .ended:
                        pointer = nil
                        hovered = nil
                        viewport.hover = nil
                        NSCursor.arrow.set()
                    }
                }
                .onTapGesture { point in onSelect(hitMap.hit(at: point)?.hit.item) }
                .overlay(alignment: .topLeading) {
                    if let hovered {
                        let frame = Self.frame(hovered.hit, lane: hovered.lane, vertical: vertical)
                        TimelineHoverPill(hit: hovered.hit, vertical: vertical)
                            .id(hovered.hit.item)
                            .frame(width: frame.width, height: frame.height)
                            .offset(x: frame.minX, y: frame.minY)
                            .allowsHitTesting(false)
                    }
                }
        }
        // Inzoomen of schuiven: de banen worden opnieuw getekend; daarna opnieuw kijken wat onder de muis ligt.
        .onChange(of: range) {
            hovered = nil
            DispatchQueue.main.async { if let pointer { find(pointer) } }
        }
    }

    private func find(_ point: CGPoint) {
        let found = hitMap.hit(at: point)
        if found?.hit.item != hovered?.hit.item { hovered = found.map { Hovered(hit: $0.hit, lane: $0.lane) } }
        (found == nil ? NSCursor.arrow : .pointingHand).set()
    }

    /// Waar het opgelichte onderdeel staat: binnen zijn baan, en breed (rechtop: hoog) genoeg om de tekst te lezen;
    /// een stip wordt een pilletje.
    static func frame(_ hit: TimelineHit, lane: CGRect, vertical: Bool) -> CGRect {
        let bounds = CGRect(origin: .zero, size: lane.size)
        var box = hit.rect
        if case .dot = hit.look {
            box = vertical ? CGRect(x: 4, y: box.midY - 11, width: lane.width - 8, height: 22)
                : CGRect(x: box.minX, y: 5, width: 24, height: 24)
        }
        box = box.intersection(bounds)
        guard !box.isNull else { return .zero }
        if vertical {
            box.size.height = min(max(box.height, 24), lane.height)
            box.origin.y = min(box.minY, lane.height - box.height)
        } else {
            box.size.width = min(max(box.width, hit.text.isEmpty ? 0 : 160), lane.width)
            box.origin.x = min(box.minX, lane.width - box.width)
        }
        return box.offsetBy(dx: lane.minX, dy: lane.minY)
    }
}

/// Een opgelicht onderdeel: zijn kleur, een rand, en de tekst die doorloopt als hij niet past.
private struct TimelineHoverPill: View {
    let hit: TimelineHit
    let vertical: Bool

    var body: some View {
        let (bg, fg, clip): (Color, Color, Bool) = switch hit.look {
        case .block(let tint): (tint.bg, tint.fg, false)
        case .away: (ThingsColor.cardBackground, ThingsColor.textSecondary, false)
        case .proposal: (ThingsColor.cardBackground, Color.fieldLabel, false)
        case .clip(let tint), .dot(let tint): (ThingsColor.cardBackground, tint.fg, true)
        }
        let shape = RoundedRectangle(cornerRadius: vertical ? 12 : 999, style: .continuous)
        HStack(spacing: 5) {
            if clip {
                Image(systemName: "doc.on.clipboard").font(.werk(size: 9.5, weight: .semibold)).foregroundStyle(fg)
            }
            Marquee(text: hit.text, running: true,
                    font: clip ? .werk(size: 11, weight: .medium, design: .monospaced) : .werk(size: 11.5, weight: .semibold),
                    onlyIfLong: true)
                .foregroundStyle(fg)
        }
        .padding(.horizontal, clip ? 7 : 10)
        .padding(.top, vertical ? 5 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: vertical ? .topLeading : .leading)
        .background(shape.fill(bg))
        .overlay(shape.strokeBorder(fg.opacity(0.3), lineWidth: 1))
        .clipShape(shape)
        .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
    }
}
