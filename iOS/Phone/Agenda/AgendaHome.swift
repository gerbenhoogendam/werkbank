import SwiftUI

/// De agenda op de iPhone: dag (werkweekstrook en uurgrid), drie werkdagen, werkweek in vijf kolommen of de lijst van
/// de komende twee weken.
/// Afspraken die met "GH" beginnen staan gewoon in het grid, net als de rest; bovenaan alleen afspraken van een hele dag.
struct AgendaHome: View {
    private let service = CalendarService.shared

    @Environment(\.scenePhase) private var scenePhase
    /// Liggend (iPhone): de hele week met het weekend smal, een uur lager.
    @Environment(\.verticalSizeClass) private var verticalSize
    /// De werkweek is de hoofdweergave (zoals op de Mac).
    @State private var mode: AgendaMode = .dag
    @State private var selected = AgendaDates.startOfDay(.now)
    @State private var openEvent: AgendaEvent?
    /// Een bestaande afspraak vasthouden en verschuiven.
    @State private var shift = AgendaShift()
    @State private var creating = false
    /// Begin van een nieuwe afspraak die in de dagweergave is aangetikt.
    @State private var createAt: Date?
    /// "Tijd schrijven" gekozen: na het sluiten van het blad de tijdinvoer openen (twee bladen tegelijk kan niet).
    @State private var writeTimeAfterClose = false
    /// Waar de nieuwe dag of week vandaan schuift: rechts bij vooruit, links bij terug.
    @State private var slideEdge: Edge = .trailing
    @Namespace private var modeLens

    private var landscape: Bool { verticalSize == .compact }
    /// Knijpen en spreiden in het grid (`AgendaPinchZoom`).
    @AppStorage(AgendaPinchZoom.key) private var zoom: Double = 1
    private var hourHeight: CGFloat { landscape ? 31 : AgendaDates.hourHeight }

    var body: some View {
        let _ = service.revision   // live meebewegen met EKEventStoreChanged
        VStack(alignment: .leading, spacing: 0) {
            topLine
                .onChange(of: EventLanding.shared.arrivals) { showArrival() }
            if service.hasAccess {
                if mode != .lijst && !(landscape && mode != .dag) {
                    AgendaDayStrip(days: AgendaDates.weekDays(of: selected), selected: selected, shown: shownDays,
                                   onSelect: select, onShiftWeek: shiftWeek)
                        .contentShape(PhRect())
                        .simultaneousGesture(weekSwipe)
                        .padding(.horizontal, Ph.isGlas ? PhSize.pad : 8)
                        .padding(.bottom, Ph.isGlas ? PhSize.rowGap : 6)
                }
                if Ph.isGlas && mode == .lijst {
                    // De lijst heeft zijn eigen kaarten per dag.
                    content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else if Ph.isGlas {
                    // Glas: het rooster is een ronde kaart op het raster van het scherm, niets steekt eruit.
                    // Links staan de uren al ingesprongen; rechts krijgt evenveel lucht.
                    content
                        // Links zes erbij: het labeltje van "nu" is breder dan de uren en viel anders buiten de kaart.
                        .padding(.leading, 6)
                        .padding(.trailing, 12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .clipShape(PhRect(radius: PhSize.card))
                        // De schaduw hoort bij het vlak erachter: op het rooster zelf tekent iOS het bij elk beeld van het
                        // scrollen apart.
                        .background(PhRect(radius: PhSize.card).fill(Ph.card)
                            .shadow(color: Ph.shade.opacity(0.06), radius: 6, y: 4))
                        .padding(.horizontal, PhSize.pad)
                        .phFabClearance()
                } else {
                content
                    // Het labeltje van "nu" is breder dan de uren en viel links van het scherm.
                    .padding(.leading, mode == .lijst ? 0 : 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(Ph.card.ignoresSafeArea(edges: .bottom))
                    .overlay(alignment: .top) { PhRect().fill(Ph.line).frame(height: 1) }
                    .clipped()
                }
            } else {
                AgendaAccessCard(service: service)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .phScreen()
        // Nieuwe afspraak: de grote knop rechtsonder, zoals de pen in Mail.
        .overlay(alignment: .bottomTrailing) {
            if service.hasAccess {
                Button { creating = true } label: {
                    Image(systemName: "plus").font(.system(size: 22, weight: .medium))
                }
                .buttonStyle(PhFabStyle())
                .accessibilityLabel("Nieuwe afspraak")
                // Dezelfde plek als de pen in Mail.
                .padding(.trailing, Ph.isGlas ? PhSize.pad + 14 : 22)
                .padding(.bottom, Ph.isGlas ? 14 : 18)
            }
        }
        .onAppear { service.refreshStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { service.refreshStatus() }
        }
        .sheet(item: $openEvent, onDismiss: {
            guard writeTimeAfterClose else { return }
            writeTimeAfterClose = false
            AppState.shared.timeEntry = .choose
        }) { event in
            AgendaEventSheet(event: event) {
                writeTimeAfterClose = true
                openEvent = nil
            }
        }
        .phFlipCover(isPresented: $creating, onDismiss: { createAt = nil }) {
            AgendaEventEditor(day: createAt ?? selected)
        }
    }

    // MARK: Kop

    /// Eén regel: de dag of de dagen, het weeknummer, (liggend) vorige/volgende, en rechts de weergave.
    private var topLine: some View {
        HStack(alignment: .center, spacing: 10) {
            Button {
                slideEdge = AgendaDates.startOfDay(.now) > selected ? .trailing : .leading
                withAnimation(.easeOut(duration: 0.2)) { selected = AgendaDates.startOfDay(.now) }
            } label: {
                if Ph.isGlas { glasTitle } else { etiketTitle }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Naar vandaag")
            Spacer(minLength: 6)
            if landscape && mode != .lijst {
                arrowButton("chevron.left", label: "Vorige") { shift(-1) }
                arrowButton("chevron.right", label: "Volgende") { shift(1) }
            }
            modeMenu
        }
        .padding(.leading, 16)
        .padding(.trailing, Ph.isGlas ? 16 : 12)
        .frame(height: Ph.isGlas ? 62 : 44)
        .padding(.top, landscape ? 0 : 4)
        .padding(.bottom, Ph.isGlas && !landscape ? 10 : 0)
    }

    /// Glas (canvas, pagina Glas): de datums klein en grijs boven een grote "Week 51".
    private var glasTitle: some View {
        VStack(alignment: .leading, spacing: 5) {
            if mode != .lijst {
                Text(mode == .dag ? title : AgendaDates.range(shownDays))
                    .font(.geist(13, .medium))
                    .foregroundStyle(Ph.ink2)
                    .lineLimit(1)
            }
            Text(mode == .lijst ? "Agenda" : "Week \(AgendaDates.week(selected))")
                .font(.geist(34, .semibold))
                .tracking(-1.2)
                .foregroundStyle(Ph.ink)
                .lineLimit(1)
                .contentTransition(.numericText())
        }
        .animation(.snappy, value: selected)
    }

    private var etiketTitle: some View {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(title)
                        .font(Ph.poster(30))
                        .foregroundStyle(Ph.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if mode != .lijst {
                        Text("WK \(AgendaDates.week(selected))")
                            .font(Ph.text(10, .semibold))
                            .phTracking(1.6)
                            .foregroundStyle(Ph.tag)
                    }
                }
    }

    private func arrowButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Group {
            if Ph.isGlas {
                // Glas: dezelfde ronde glazen knop als overal.
                Button(action: action) { Image(systemName: symbol) }
                    .buttonStyle(PhIconButtonStyle(size: PhSize.rowSmall))
            } else {
                Button(action: action) {
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Ph.ink2)
                        .frame(width: 32, height: 30)
                        .phWell()
                        .contentShape(PhRect())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityLabel(label)
    }

    /// Het knopje rechts: kies de weergave (werkweek, dag, 3 dagen, lijst) of ga naar vandaag.
    @ViewBuilder private var modeMenu: some View {
        if Ph.isGlas { glasModes } else { etiketModeMenu }
    }

    /// Glas: de vier weergaven als iconen in één baan (dag, drie dagen, werkweek, lijst); de gekozen is wit.
    private var glasModes: some View {
        HStack(spacing: 2) {
            modeButton(.dag, symbol: "1.square", label: "Dag")
            modeButton(.drie, symbol: "3.square", label: "3 dagen")
            modeButton(.week, symbol: "5.square", label: "Werkweek")
            modeButton(.lijst, symbol: "list.bullet", label: "Lijst")
        }
        .padding(3)
        .modifier(PhTrack())
    }

    private func modeButton(_ value: AgendaMode, symbol: String, label: String) -> some View {
        let on = mode == value
        return Button {
            withAnimation(PhMotion.slide) { mode = value }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(on ? Ph.ink : Ph.ink2)
                .frame(width: 38, height: 38)
                .background { if on { PhChosen().matchedGeometryEffect(id: "mode", in: modeLens) } }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var etiketModeMenu: some View {
        Menu {
            Picker("Weergave", selection: $mode.animation(.easeOut(duration: 0.15))) {
                Text("Werkweek").tag(AgendaMode.week)
                Text("Dag").tag(AgendaMode.dag)
                Text("3 dagen").tag(AgendaMode.drie)
                Text("Lijst").tag(AgendaMode.lijst)
            }
            Divider()
            Button("Vandaag") {
                withAnimation(.easeOut(duration: 0.2)) { selected = AgendaDates.startOfDay(.now) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(modeTitle.phCaps)
                    .font(Ph.text(11, .semibold))
                    .phTracking(1.3)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(Ph.ink)
            .padding(.leading, Ph.isGlas ? 14 : 11)
            .padding(.trailing, Ph.isGlas ? 12 : 9)
            .frame(height: Ph.isGlas ? 38 : 32)
            .background {
                if Ph.isGlas { PhGlass() } else { PhRect().fill(Ph.card).shadow(color: Ph.shade.opacity(0.1), radius: 0, y: 1) }
            }
            .overlay(PhRect().strokeBorder(Ph.isGlas ? .clear : Ph.edge, lineWidth: 1))
            .background(PhRect().fill(Ph.rule).offset(y: 2))
            .contentShape(PhRect())
        }
        .accessibilityLabel("Weergave: \(modeTitle)")
    }

    private var modeTitle: String {
        switch mode {
        case .week: "Werkweek"
        case .dag: "Dag"
        case .drie: "3 dagen"
        case .lijst: "Lijst"
        }
    }

    private var title: String {
        switch mode {
        case .dag: return "\(AgendaDates.weekdayShort(selected)) \(AgendaDates.dayMonthShort(selected))"
        case .drie: return AgendaDates.shortRange(threeDays)
        case .week: return AgendaDates.shortRange(landscape ? AgendaDates.weekDays(of: selected) : AgendaDates.workdays(of: selected))
        case .lijst: return "Agenda"
        }
    }

    // MARK: Navigeren

    /// 3 dagen: drie werkdagen vanaf de gekozen dag; vanaf zaterdag of zondag zaterdag, zondag en maandag.
    private var threeDays: [Date] { AgendaDates.threeDays(from: selected) }

    /// De dagen die het raster nu toont (voor de lijn onder de strook).
    private var shownDays: [Date] {
        switch mode {
        case .dag: [selected]
        case .drie: threeDays
        case .week: AgendaDates.workdays(of: selected)
        case .lijst: []
        }
    }

    /// Een dag kiezen (strook of kop boven de kolommen): zaterdag of zondag opent 3 dagen (za, zo, ma); in de
    /// werkweek opent een werkdag die dag; anders wordt het de gekozen dag in dezelfde weergave.
    /// Een nieuwe afspraak op een andere dag: de agenda gaat naar die dag, zodat hij in beeld landt.
    private func showArrival() {
        guard let start = EventLanding.shared.arrival else { return }
        let day = AgendaDates.startOfDay(start)
        if !shownDays.contains(day) { selected = day }
    }

    private func select(_ day: Date) {
        slideEdge = day > selected ? .trailing : .leading
        withAnimation(.easeOut(duration: 0.2)) {
            if AgendaDates.isWeekend(day) {
                mode = .drie
            } else if mode == .week {
                mode = .dag
            }
            selected = AgendaDates.startOfDay(day)
        }
    }

    /// Dag: een dag verder of terug (ook het weekend); 3 dagen: de volgende of vorige drie; week: een week.
    private func shift(_ step: Int) {
        slideEdge = step > 0 ? .trailing : .leading
        withAnimation(.easeOut(duration: 0.22)) {
            switch mode {
            case .dag: selected = AgendaDates.adding(days: step, to: selected)
            case .drie:
                let days = threeDays
                if step > 0 {
                    selected = AgendaDates.adding(days: 1, to: days.last ?? selected)
                } else {
                    selected = AgendaDates.adding(days: -3, to: days.first ?? selected)
                }
            case .week: selected = AgendaDates.adding(days: 7 * step, to: selected)
            case .lijst: break
            }
        }
    }

    private func shiftWeek(_ step: Int) {
        slideEdge = step > 0 ? .trailing : .leading
        withAnimation(.easeOut(duration: 0.22)) {
            selected = AgendaDates.adding(days: 7 * step, to: selected)
        }
    }

    /// Vegen over het raster: naar links vooruit, naar rechts terug (niet terwijl je een afspraak verschuift).
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .onEnded { value in
                guard !AgendaPinchZoom.justPinched, let step = Self.swipeStep(value) else { return }
                shift(step)
            }
    }

    /// Vegen over de strook met dagen: een hele week verder of terug, dezelfde dag van de week.
    private var weekSwipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .onEnded { value in
                guard let step = Self.swipeStep(value) else { return }
                shiftWeek(step)
            }
    }

    /// Een veeg telt als hij vooral horizontaal is en ver genoeg gaat (of snel genoeg).
    private static func swipeStep(_ value: DragGesture.Value) -> Int? {
        let dx = value.translation.width
        let dy = value.translation.height
        let flick = value.predictedEndTranslation.width
        guard abs(dx) > abs(dy) * 1.4, abs(dx) > 50 || abs(flick) > 140 else { return nil }
        return dx < 0 ? 1 : -1
    }

    // MARK: Inhoud

    private func open(_ event: AgendaEvent) {
        // Het loslaten na knijpen is geen tik op de afspraak eronder.
        guard !AgendaPinchZoom.justPinched else { return }
        openEvent = event
    }

    private func fetch(from start: Date, to end: Date) -> [AgendaEvent] {
        // Werkweek bladert per 7 dagen (5 dagen in beeld); dag en 3 dagen per lengte van de periode.
        service.events(from: start, to: end, hiddenCalendarIDs: AppSettings.hiddenCalendarIDs, prefetchNeighbors: true,
                       step: mode == .week ? 7 : nil)
            .filter { !$0.isEarlyDayOff }
    }

    /// Vandaag tot en met de komende veertien dagen (de lijst).
    private var upcoming: [AgendaEvent] {
        let today = AgendaDates.startOfDay(.now)
        return service.events(from: today, to: AgendaDates.adding(days: AgendaListView.dayCount, to: today),
                              hiddenCalendarIDs: AppSettings.hiddenCalendarIDs).filter { !$0.isEarlyDayOff }
    }

    @ViewBuilder private var content: some View {
        switch mode {
        case .dag:
            let dayEvents = fetch(from: selected, to: AgendaDates.adding(days: 1, to: selected))
                .filter { $0.overlaps(day: selected) }
            VStack(alignment: .leading, spacing: 0) {
                if dayEvents.contains(where: \.isAllDay) {
                    AgendaPersonalBand(events: dayEvents.filter(\.isAllDay), onOpen: open)
                }
                AgendaDayGrid(day: selected, events: dayEvents.filter { !$0.isAllDay }, unitHeight: hourHeight,
                              zoom: $zoom, shift: shift, onOpen: open, onCreate: { start in
                                  guard !AgendaPinchZoom.justPinched else { return }
                                  createAt = start
                                  creating = true
                              })
            }
            .id(selected)
            .transition(.push(from: slideEdge))
            .contentShape(PhRect())
            .simultaneousGesture(swipe, including: shift.move == nil ? .all : .subviews)
        case .drie:
            columns(threeDays, header: true)
        case .week:
            if landscape {
                // Liggend: de hele week, zaterdag en zondag smal erachter.
                columns(AgendaDates.weekDays(of: selected), header: true, weights: [1, 1, 1, 1, 1, 0.42, 0.42])
            } else {
                columns(AgendaDates.workdays(of: selected), header: false)
            }
        case .lijst:
            AgendaListView(events: upcoming, onOpen: open)
        }
    }

    /// 3 dagen en Werkweek: dagen als kolommen; alleen afspraken van een hele dag bovenaan.
    @ViewBuilder private func columns(_ days: [Date], header: Bool, weights: [CGFloat]? = nil) -> some View {
        let first = days.first ?? selected
        let end = AgendaDates.adding(days: 1, to: days.last ?? selected)
        let events = fetch(from: first, to: end).filter { event in days.contains { event.overlaps(day: $0) } }
        VStack(spacing: 0) {
            if events.contains(where: \.isAllDay) {
                AgendaPersonalBand(events: events.filter(\.isAllDay), onOpen: open)
            }
            AgendaWeekGrid(days: days, events: events.filter { !$0.isAllDay }, weights: weights, showsHeader: header,
                           unitHeight: hourHeight, zoom: $zoom, shift: shift, onOpen: open, onSelectDay: select)
        }
        .id(first)
        .transition(.push(from: slideEdge))
        .simultaneousGesture(swipe, including: shift.move == nil ? .all : .subviews)
    }
}
