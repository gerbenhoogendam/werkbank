import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import WerkbankCore

// MARK: - Voorkeuren

private struct DayFrameKey: PreferenceKey {
    static var defaultValue: [Date: CGRect] = [:]
    static func reduce(value: inout [Date: CGRect], nextValue: () -> [Date: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}


/// Hoe ver het raster gescrold is (bovenkant van de inhoud, zonder de 8 pt marge).
private struct AgendaScrollTopKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Een gewone klasse: bijhouden waar het raster staat zonder dat de agenda bij elke scrollstap opnieuw tekent.
private final class ScrollTopBox {
    var value: CGFloat = 0
}

private struct ZoomLanding: Equatable {
    var zoom: CGFloat
    var from: Int
    var id = UUID()
}


private struct AgendaConfig: Equatable {
    var hourHeight: CGFloat
    var startHour: Int
    var endHour: Int
}

private let gutterWidth: CGFloat = 46
private let popoverWidth: CGFloat = 272
private let popoverHeightEstimate: CGFloat = 300

// MARK: - Agenda

/// Werkweek- of dagagenda met EventKit, klikbare afspraken en inplannen door een kaart te slepen.
struct AgendaView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    @Environment(DragCoordinator.self) private var drag

    @AppStorage(SettingsKey.agendaMode) private var agendaMode = "week"
    @AppStorage(SettingsKey.workDays) private var workDaysRaw = "1,2,3,4,5"
    @AppStorage(SettingsKey.startHour) private var startHourSetting = 8
    @AppStorage(SettingsKey.endHour) private var endHourSetting = 18
    @AppStorage(SettingsKey.hiddenCalendars) private var disabledRaw = ""   // uitgezet in Voorkeuren
    @AppStorage(SettingsKey.agendaHidden) private var headerHiddenRaw = ""  // uitgevinkt boven de agenda

    private let service = CalendarService.shared
    private let calendar = Calendar(identifier: .iso8601)

    @State private var offset = 0
    /// Hoeveel stappen `go` in totaal schoof (weken, in de dagweergave dagen): de dagkolommen en dagkoppen heten "datum
    /// min zoveel stappen". Een weekstap houdt zo dezelfde kolommen (alleen nieuwe inhoud; nieuwe kolommen maken gaf een
    /// hapering bij de wissel), een dagstap van het wieltje (`stepDays`) schuift ze op zoals voorheen.
    @State private var slidSteps = 0
    /// Weekweergave: zoveel werkdagen later beginnen dan maandag (het dagenwieltje), 0 tot het aantal werkdagen.
    @State private var dayShift = 0
    /// Middenklik op het zoomwieltje: de werkdag van 7 tot 17 uur precies in beeld.
    @State private var fitRequest = 0
    @State private var scrollHour = 8
    /// Glas: ingezoomd in de tijd (met het wieltje), 1 = de hele werkdag past.
    @State private var zoom: CGFloat = 1
    /// Hoogte van het raster: is die te laag voor de afspraakeditor, dan krijgt die het hele agendavlak.
    @State private var gridHeight: CGFloat = 1000
    @State private var eventDrag = EventDrag()
    @State private var weekSlide = WeekSlideState()
    /// De muis staat boven de agenda: dan gaan ⌘← en ⌘→ per week.
    @State private var hovering = false
    /// Een afspraak van de hele dag die na een vraag weg moet (rechtermuisknop › Verwijderen).
    @State private var pendingDelete: AgendaEvent?
    /// Breedte van alle agenda-knoppen samen (boven de agenda).
    @State private var chipsWidth: CGFloat = 460
    /// Een wieltje heeft stappen klaarstaan (de tegel staat ernaast): de agenda staat even lichter.
    @State private var wheelPreviewing = false
    /// Hoe ver het raster gescrold is (punten); in een doosje, zodat scrollen de agenda niet opnieuw laat tekenen.
    @State private var scrollTop = ScrollTopBox()
    /// Het zoomwieltje is losgelaten: deze zoom, met dit uur bovenaan.
    @State private var zoomLanding: ZoomLanding?

    private var startHour: Int { min(max(startHourSetting, 0), 23) }
    private var endHour: Int { min(max(endHourSetting, startHour + 1), 24) }
    private var hours: Int { endHour - startHour }
    private var disabledIDs: Set<String> { AppSettings.parseHidden(disabledRaw) }
    private var headerHiddenIDs: Set<String> { AppSettings.parseHidden(headerHiddenRaw) }
    /// Wat niet getoond wordt: uitgezet in Voorkeuren of uitgevinkt boven de agenda.
    private var hiddenIDs: Set<String> { disabledIDs.union(headerHiddenIDs) }
    private var isDayMode: Bool { agendaMode == "day" }

    var body: some View {
        Group {
            if service.hasAccess {
                agendaBody
            } else {
                CalendarAccessView(service: service)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.weekSlide, weekSlide)
        // Testmodus: `-weekStepTest YES` klikt na vijf seconden zes keer een week verder (om de animatie te meten).
        .task {
            guard TestMode.isOn, UserDefaults.standard.bool(forKey: "weekStepTest") else { return }
            try? await Task.sleep(for: .seconds(5))
            for _ in 0..<6 {
                go(1)
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
        // De kijkronde van de beeldmeter (`FrameMeter.lookRound`): een week verder of terug.
        .onReceive(NotificationCenter.default.publisher(for: FrameMeter.weekStep)) { note in go(note.object as? Int ?? 1) }
        // Testmodus: `-agendaZoomTest 2` zoomt na vijf seconden ×2 rond het midden, alsof er geknepen wordt.
        .task {
            let factor = UserDefaults.standard.double(forKey: "agendaZoomTest")
            guard TestMode.isOn, factor > 0 else { return }
            try? await Task.sleep(for: .seconds(5))
            NotificationCenter.default.post(name: AgendaPinchZoom.testNotification, object: CGFloat(factor))
        }
        // Karmijn: tekst en lijnen altijd voor een donker vlak; de achtergrond eronder volgt wel licht of donker.
        .darkScheme(ThemeStore.shared.theme.darkAgenda)
        .background(WindowGradient.inner(ThingsColor.agendaBackground))
        // Als voorkeur (preference) kwam de maat niet aan: hij bleef 0, en bij bladeren schoof een week dan maar 600
        // punten weg (op een brede agenda bleef de rechterhelft in beeld staan tot de nieuwe week kwam).
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .main) } action: { drag.agenda.frame = $0 }
        .coordinateSpace(.named(EventHoverState.space))
        .overlay(alignment: .topLeading) { EventHoverOverlay() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            service.refreshStatus()
        }
        .onHover { hovering = $0 }
        .modifier(WeekArrowKeys(active: {
            !EventLanding.shared.monthOpen && (hovering || EventDetailStore.shared.isExpanded)
        }) { go($0) })
    }

    // MARK: Dagen

    private var days: [Date] { days(offset: offset, dayShift: dayShift) }

    private func days(offset: Int, dayShift: Int) -> [Date] {
        let today = calendar.startOfDay(for: .now)
        if isDayMode {
            return [calendar.date(byAdding: .day, value: offset, to: today) ?? today]
        }
        let anchor = calendar.date(byAdding: .weekOfYear, value: offset, to: today) ?? today
        let monday = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: anchor)) ?? anchor
        let week = AppSettings.parseWorkDays(workDaysRaw).compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: monday) }
        guard dayShift > 0, dayShift < week.count else { return week }
        // Even veel werkdagen, `dayShift` werkdagen later: de laatste lopen door in de volgende week.
        let next = week.compactMap { calendar.date(byAdding: .day, value: 7, to: $0) }
        return Array((week + next)[dayShift..<(dayShift + week.count)])
    }

    /// Het dagenwieltje: een dag verder of terug (in de weekweergave een werkdag; na de laatste de volgende week).
    private func stepDays(_ delta: Int) {
        guard !isDayMode else { go(delta); return }
        let target = shifted(delta)
        withAnimation(.easeOut(duration: 0.2)) {
            offset = target.offset
            dayShift = target.dayShift
        }
    }

    /// Waar `delta` werkdagen verder uitkomt (weekweergave), of `delta` dagen (dagweergave).
    private func shifted(_ delta: Int) -> (offset: Int, dayShift: Int) {
        let count = AppSettings.parseWorkDays(workDaysRaw).count
        guard !isDayMode, count > 0 else { return (offset + delta, dayShift) }
        let total = offset * count + dayShift + delta
        let weeks = Int((Double(total) / Double(count)).rounded(.down))
        return (weeks, total - weeks * count)
    }

    /// De tegel naast het dagenwieltje: de week (of de dagen) waar je landt en hoe ver dat is.
    private func dayPreview(_ delta: Int) -> WheelPreview {
        let target = shifted(delta)
        let shown = days(offset: target.offset, dayShift: target.dayShift)
        guard let first = shown.first, let last = shown.last else { return WheelPreview(main: "") }
        let sign = delta > 0 ? "+" : "−"
        if isDayMode {
            return WheelPreview(main: DutchDate.weekdayAndDay(first),
                                step: "\(sign)\(abs(delta)) \(abs(delta) == 1 ? "dag" : "dagen")")
        }
        let count = max(1, AppSettings.parseWorkDays(workDaysRaw).count)
        let step = delta % count == 0
            ? "\(sign)\(abs(delta) / count) \(abs(delta) == count ? "week" : "weken")"
            : "\(sign)\(abs(delta)) \(abs(delta) == 1 ? "dag" : "dagen")"
        let day = { (d: Date) in "\(DutchDate.weekdayShort(d)) \(calendar.component(.day, from: d))" }
        let main = target.dayShift == 0 ? "Week \(DutchDate.isoWeek(first))" : "\(day(first)) – \(day(last))"
        return WheelPreview(main: main, step: step, detail: "\(DutchDate.short(first)) – \(DutchDate.short(last))")
    }

    // MARK: Zoomwieltje

    /// Zoom na `steps` stappen van het zoomwieltje (een kwart per stap, van 1 tot 3).
    /// Zo laag mag een uur worden als alles in beeld moet: ook in een klein venster past 07–17 dan helemaal (was 46).
    static let minHourHeight: CGFloat = 22

    private func zoom(after steps: Int) -> CGFloat { min(3, max(1, zoom + CGFloat(steps) * 0.25)) }

    /// Niet verder dan helemaal in- of uitgezoomd.
    private func zoomLimit(_ steps: Int) -> Int {
        min(Int(((3 - zoom) / 0.25).rounded()), max(-Int(((zoom - 1) / 0.25).rounded()), steps))
    }

    /// Welke uren in beeld staan na `steps` stappen: het midden blijft staan, het eerste uur is heel.
    private func zoomTarget(_ steps: Int) -> (zoom: CGFloat, from: Int, span: Double) {
        let target = zoom(after: steps)
        let room = max(1, gridHeight - 56)
        let base = max(Self.minHourHeight, room / CGFloat(hours))
        let span = Double(room / (base * target))
        let middle = Double(startHour) + Double(max(0, scrollTop.value) / (base * zoom)) + Double(room / (base * zoom)) / 2
        let latest = max(Double(startHour), Double(endHour) - span)
        let from = Int(min(max(middle - span / 2, Double(startHour)), latest).rounded(.down))
        return (target, from, min(span, Double(endHour - from)))
    }

    private func zoomPreview(_ steps: Int) -> WheelPreview {
        let target = zoomTarget(steps)
        // Op halve uren naar beneden: eindtijd en aantal uur in de tegel kloppen met elkaar.
        let half = max(0.5, (target.span * 2).rounded(.down) / 2)
        let end = Double(target.from) + half
        let time = String(format: "%02d:%02d", Int(end), end.truncatingRemainder(dividingBy: 1) == 0 ? 0 : 30)
        let hoursText = half == half.rounded() ? "\(Int(half))" : String(format: "%.1f", half).replacingOccurrences(of: ".", with: ",")
        return WheelPreview(main: String(format: "%02d:00 – ", target.from) + time, detail: "\(hoursText) uur in beeld")
    }

    /// Knijpen of ⌘-scrollen: de zoom (1 tot 3, net als het wieltje) maal `factor`, zonder in stappen te springen.
    /// Geeft de verhouding nieuw/oud (het uur wordt zoveel hoger), of nil als hij al helemaal in of uit staat.
    private func pinch(_ factor: CGFloat) -> CGFloat? {
        let new = min(3, max(1, zoom * factor))
        guard abs(new - zoom) > 0.0001 else { return nil }
        let ratio = new / zoom
        zoom = new
        return ratio
    }

    private func landZoom(_ steps: Int) {
        let target = zoomTarget(steps)
        guard target.zoom != zoom else { return }
        zoomLanding = ZoomLanding(zoom: target.zoom, from: target.from)
    }

    /// Terug naar deze week (of vandaag), vanaf maandag.
    private func goToday() {
        withAnimation(.easeOut(duration: 0.2)) { dayShift = 0 }
        go(-offset)
    }

    /// Naar de week (of dag) van `date`, vanuit de tijdlijn.
    private func jump(to date: Date) {
        guard !EventDetailStore.shared.justClosed else { return }
        let today = calendar.startOfDay(for: .now)
        let target: Int
        if isDayMode {
            target = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day ?? 0
        } else {
            let week = { (d: Date) in calendar.dateInterval(of: .weekOfYear, for: d)?.start ?? d }
            target = calendar.dateComponents([.weekOfYear], from: week(today), to: week(date)).weekOfYear ?? 0
        }
        dayShift = 0
        go(target - offset, pace: 0.5)
    }

    /// Een week (of dag) verder of terug, met de schuifbeweging van `WeekSlide`. Komt er een stap bij terwijl het nog
    /// schuift (het wieltje), dan gaat die meteen.
    private func go(_ delta: Int, pace: Double = 1) {
        guard delta != 0 else { return }
        guard weekSlide.slide.phase == .rest else { offset += delta; slidSteps += delta; return }
        // De nieuwe week alvast ophalen terwijl de oude wegschuift (zelfde periode als `agendaBody` straks vraagt).
        let next = days(offset: offset + delta, dayShift: dayShift)
        if let first = next.first, let last = next.last, let end = calendar.date(byAdding: .day, value: 1, to: last) {
            service.prefetch(from: first, to: end, hiddenCalendarIDs: hiddenIDs)
        }
        let slide = WeekSlide(phase: .out, direction: delta > 0 ? 1 : -1, distance: max(600, drag.agenda.frame.width), pace: pace)
        weekSlide.slide = slide
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(slide.outTotal))
            offset += delta
            slidSteps += delta
            weekSlide.slide.phase = .before
            // Even laten staan zodat de nieuwe week eerst op zijn beginplek getekend is (anders sprong hij er soms in).
            try? await Task.sleep(for: .milliseconds(40))
            weekSlide.slide.phase = .rest
        }
    }

    /// Identiteit van een dagkolom: de datum, teruggerekend over de stappen die `go` schoof (zie `slidSteps`).
    private func columnID(_ day: Date) -> Date {
        calendar.date(byAdding: .day, value: -(isDayMode ? 1 : 7) * slidSteps, to: day) ?? day
    }

    private func dayEnd(_ day: Date) -> Date {
        calendar.date(byAdding: .hour, value: endHour, to: calendar.startOfDay(for: day)) ?? day
    }

    private var title: String {
        let days = days
        guard let first = days.first, let last = days.last else { return "" }
        if isDayMode { return DutchDate.weekdayAndDay(first) }
        return "Week \(DutchDate.isoWeek(first)) · \(DutchDate.short(first)) – \(DutchDate.short(last))"
    }

    /// In een thema: de kop in twee delen ("Week 44" en "26 okt – 30 okt").
    private var titleParts: (main: String, detail: String) {
        let days = days
        guard let first = days.first, let last = days.last else { return ("", "") }
        if isDayMode { return (DutchDate.weekdayAndDay(first), "") }
        return ("Week \(DutchDate.isoWeek(first))", "\(DutchDate.short(first)) – \(DutchDate.short(last))")
    }

    /// Korte maand ("okt"), of twee als de week over een maandgrens loopt ("okt/nov").
    private var shortMonth: String {
        let days = days
        guard let first = days.first, let last = days.last else { return "" }
        func month(_ date: Date) -> String { DutchDate.short(date).split(separator: " ").last.map(String.init) ?? "" }
        return month(first) == month(last) ? month(first) : "\(month(first))/\(month(last))"
    }

    /// Drukproef: "26–30" in inkt, "okt -" in rood en "week 44." grijs, zoals de koppen van de poster.
    private var drukproefTitle: Text {
        Text(splitTitle.days).foregroundColor(ThingsColor.textPrimary)
            + Text(" \(shortMonth) -").foregroundColor(ThingsColor.today)
            + Text(" week \(weekCounter.week).").foregroundColor(ThingsColor.textSecondary)
    }

    /// Weeknummer en het aantal weken in dat jaar (Tischsuper: "44 / 52").
    private var weekCounter: (week: Int, total: Int) {
        let date = days.first ?? .now
        let iso = Calendar(identifier: .iso8601)
        return (DutchDate.isoWeek(date), iso.range(of: .weekOfYear, in: .yearForWeekOfYear, for: date)?.count ?? 52)
    }

    /// De dagen ("26–30") en de maand ("oktober") los, voor koppen die ze elk anders zetten (Karmijn, Principes, Drukproef).
    private var splitTitle: (days: String, month: String) {
        let days = days
        guard let first = days.first, let last = days.last else { return ("", "") }
        let from = calendar.component(.day, from: first)
        if isDayMode { return ("\(from)", DutchDate.month(first)) }
        let to = calendar.component(.day, from: last)
        let sameMonth = calendar.component(.month, from: first) == calendar.component(.month, from: last)
        return ("\(from)–\(to)", sameMonth ? DutchDate.month(first) : "\(DutchDate.month(first)) / \(DutchDate.month(last))")
    }

    // MARK: Inhoud

    private var agendaBody: some View {
        let days = days
        _ = service.revision   // live meebewegen met EKEventStoreChanged
        let rangeStart = days.first ?? .now
        let rangeEnd = calendar.date(byAdding: .day, value: 1, to: days.last ?? .now) ?? .now
        let fetched = service.events(from: rangeStart, to: rangeEnd, hiddenCalendarIDs: hiddenIDs, prefetchNeighbors: true,
                                      step: isDayMode ? 1 : 7)
            .filter { !$0.isEarlyDayOff }
        let allDay = fetched.filter(\.isAllDay)

        return VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 0) {
                header
                AgendaEnlargeButton()
                    .padding(.trailing, 14)
                    .padding(.bottom, 37)
            }
            .zIndex(1)
            // Glas: de hele-dagafspraken staan op de regel met de dagen (meer ruimte voor de uren).
            let glas = ThemeStore.shared.look == .glas
            dayHeaderRow(days, allDay: glas ? allDay : [])
                .opacity(wheelPreviewing ? 0.45 : 1)
            if !allDay.isEmpty && !glas { allDayRow(days, allDay) }
            Rectangle().fill(ThingsColor.separator).frame(height: 1)

            GeometryReader { geo in
                // 8 pt boven, 48 pt onder (ruimte voor het "Eind … Volgende"-label bij een afspraak tot einde dag).
                let hourHeight = max(Self.minHourHeight, (geo.size.height - 56) / CGFloat(hours)) * zoom
                let config = AgendaConfig(hourHeight: hourHeight, startHour: startHour, endHour: endHour)

                ScrollViewReader { proxy in
                    ScrollView {
                        HStack(alignment: .top, spacing: 0) {
                            hourGutter(hourHeight, showsNow: days.contains { calendar.isDateInToday($0) })
                            HStack(alignment: .top, spacing: 0) {
                            ForEach(days.map { (columnID($0), $0) }, id: \.0) { _, day in
                                DayColumn(
                                    day: day,
                                    events: events(on: day, in: fetched),
                                    startHour: startHour,
                                    endHour: endHour,
                                    hourHeight: hourHeight,
                                    dayEnd: dayEnd(day),
                                    onTapEvent: { EventDetailStore.shared.present(.existing($0), day: day) },
                                    onCreate: { start, end in EventDetailStore.shared.present(.new(start: start, end: end), day: day) },
                                    eventDrag: eventDrag
                                )
                            }
                            }
                            .background(TimelineWell())
                            .background {
                                if ThemeStore.shared.look == .puls {
                                    PulsAgendaGlow(days: days, startHour: startHour, hourHeight: hourHeight)
                                }
                            }
                        }
                        .overlay(alignment: .topLeading) {
                            if ThemeStore.shared.look == .tischsuper, days.contains(where: { calendar.isDateInToday($0) }) {
                                AgendaNeedle(startHour: startHour, endHour: endHour, hourHeight: hourHeight)
                            }
                        }
                        .background {
                            GeometryReader { content in
                                Color.clear.preference(key: AgendaScrollTopKey.self,
                                                       value: -content.frame(in: .named("agendaScroll")).minY)
                            }
                        }
                        // Knijpen en ⌘-scrollen: meer of minder uren in beeld, rond de muis.
                        .background(AgendaPinchZoom(active: { hovering }, onZoom: pinch))
                        .padding(.top, 8)
                        .padding(.trailing, 4)
                        .padding(.bottom, 48)
                    }
                    .coordinateSpace(.named("agendaScroll"))
                    .onPreferenceChange(AgendaScrollTopKey.self) { scrollTop.value = $0 }
                    .scrollIndicators(.never)
                    // Glas: het raster loopt door tot onderaan en vervaagt daar boven de tijdlijn.
                    .mask {
                        VStack(spacing: 0) {
                            Rectangle()
                            if ThemeStore.shared.look == .glas {
                                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                                    .frame(height: 44)
                            }
                        }
                    }
                    .onAppear {
                        // Net een afspraak bewaard: begin bij zijn uur, zodat hij in beeld landt.
                        let hour = EventLanding.shared.arrivalHour ?? calendar.component(.hour, from: .now) - 1
                        scrollHour = min(max(hour, startHour), max(startHour, endHour - 1))
                        proxy.scrollTo("hour-\(scrollHour)", anchor: .top)
                    }
                    .onChange(of: EventLanding.shared.arrivals) {
                        // Een nieuwe afspraak landt in beeld: schuif alleen als zijn uur buiten beeld staat (geen anker).
                        guard let hour = EventLanding.shared.arrivalHour else { return }
                        scrollHour = min(max(hour, startHour), max(startHour, endHour - 1))
                        withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo("hour-\(scrollHour)") }
                    }
                    .task(id: (drag.isDragging && drag.region == .agenda) || eventDrag.isDragging) {
                        await autoScroll(proxy)
                    }
                    .onChange(of: zoomLanding) { _, landing in
                        // Het zoomwieltje losgelaten: zoomen en het uur uit de tegel bovenaan zetten.
                        guard let landing else { return }
                        withAnimation(.easeOut(duration: 0.25)) { zoom = landing.zoom }
                        scrollHour = landing.from
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(30))
                            withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("hour-\(landing.from)", anchor: .top) }
                        }
                    }
                    .onChange(of: fitRequest) {
                        // Van 7 tot 17 uur (binnen de ingestelde uren), op dezelfde ruimte als de hele dag bij zoom 1.
                        let from = min(max(7, startHour), endHour - 1)
                        let to = max(min(17, endHour), from + 1)
                        let room = geo.size.height - 56
                        let base = max(Self.minHourHeight, room / CGFloat(hours))
                        withAnimation(.easeOut(duration: 0.25)) { zoom = min(3, max(1, room / CGFloat(to - from) / base)) }
                        scrollHour = from
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(30))
                            withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("hour-\(from)", anchor: .top) }
                        }
                    }
                }
                // Glas: de tijdlijn als dunne strook onderin, alleen daar aan te wijzen (onder het afspraakvenster).
                .overlay(alignment: .bottom) {
                    if ThemeStore.shared.look == .glas {
                        // Onder de dagen, niet over de uurlabels.
                        AgendaTimeline(hiddenIDs: hiddenIDs, shown: days, onPick: jump(to:))
                            .padding(.leading, gutterWidth)
                            .padding(.trailing, 14)
                            .padding(.bottom, 6)
                    }
                }
                .opacity(wheelPreviewing ? 0.45 : 1)
                .animation(.easeOut(duration: 0.15), value: wheelPreviewing)
                .overlay(alignment: .topLeading) {
                    if gridHeight >= Self.roomyGrid { eventDetail(in: geo.size, days: days) }
                }
                .onChange(of: config, initial: true) { _, new in
                    drag.agenda.hourHeight = new.hourHeight
                    drag.agenda.startHour = new.startHour
                    drag.agenda.endHour = new.endHour
                }
                .onChange(of: geo.size, initial: true) { _, new in
                    drag.agenda.scrollViewport = geo.frame(in: .main)
                    gridHeight = new.height
                }
            }
        }
        .eventDeletionDialog($pendingDelete)
        // Laag raster (agenda als strook onder het board): de editor over het hele agendavlak, kop en dagen inbegrepen.
        .overlay {
            if gridHeight < Self.roomyGrid, let presented = EventDetailStore.shared.presented {
                let radius: CGFloat = ThemeStore.shared.look == .etiket ? 0 : 12
                EventDetailView(target: presented.target) { EventDetailStore.shared.close() }
                    .id(presented.id)
                    .background(ThingsColor.backgroundContent)
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Self.detailEdge))
                    .modifier(EditorDropShadow())
                    .padding(4)
            }
        }
        .coordinateSpace(.named("agenda"))
        .onPreferenceChange(DayFrameKey.self) { drag.agenda.dayFrames = $0 }
        // In een eigen view: zo rekent alleen de popover mee bij elke muisbeweging van het concept, niet de hele agenda.
        .overlay(alignment: .topLeading) {
            ScheduleConfirmLayer(onSchedule: schedule)
        }
        .overlay { EventDragLayer(drag: eventDrag) }
        .onChange(of: disabledRaw, initial: true) { _, _ in eventDrag.disabledCalendarIDs = disabledIDs }
        .confirmationDialog(
            "Herhalende afspraak",
            isPresented: Binding(get: { eventDrag.pending != nil }, set: { if !$0 { eventDrag.dismissPending() } }),
            titleVisibility: .visible,
            presenting: eventDrag.pending
        ) { pending in
            Button("Alleen deze afspraak") { eventDrag.perform(pending, thisAndFuture: false) }
            Button("Deze en alle volgende") { eventDrag.perform(pending, thisAndFuture: true) }
            Button("Annuleer", role: .cancel) { eventDrag.dismissPending() }
        } message: { pending in
            Text(pending.question)
        }
        .onAppear {
            drag.onAgendaDrop = { card, slot in
                let end = Scheduling.defaultEnd(start: slot.start, dayEnd: dayEnd(slot.day))
                drag.draft = ScheduleDraft(cardID: card.id, todoTitle: card.title, day: slot.day,
                                           start: slot.start, end: end, step: .end)
            }
        }
    }

    /// Detailvenster van een afspraak, over de kolom van die dag (minstens 360 pt breed, binnen de agenda).
    /// De positie volgt uit de indeling zelf (uren-kolom plus even brede dagkolommen), niet uit gemeten frames.
    @ViewBuilder private func eventDetail(in size: CGSize, days: [Date]) -> some View {
        let store = EventDetailStore.shared
        if let presented = store.presented, !days.isEmpty {
            ZStack(alignment: .topLeading) {
            let index = days.firstIndex { calendar.isDate($0, inSameDayAs: presented.day) } ?? 0
            let columnWidth = max(1, (size.width - gutterWidth - 4) / CGFloat(days.count))
            let frame = Self.detailFrame(index: index, dayCount: days.count, columnWidth: columnWidth, width: size.width)
            let x = frame.x, width = frame.width
            let radius: CGFloat = ThemeStore.shared.look == .etiket ? 0 : 12
            EventDetailView(target: presented.target) { store.close() }
                .id(presented.id)
                .frame(width: width, height: max(200, size.height - 8))
                .background(ThingsColor.backgroundContent)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Self.detailEdge))
                .modifier(EditorDropShadow())
                .offset(x: x, y: 4)
            // Naar een andere dag in de editor: die dag klapt open in de kolom van de aangeklikte dag, naast de editor
            // (daar is plaats, die dag bedekt de editor niet).
            if let preview = store.preview {
                let dayX = gutterWidth + columnWidth * CGFloat(index)
                let onRight = dayX >= x + width - 1
                let space = onRight ? size.width - 4 - (x + width + 6) : x - 6 - 4
                let previewWidth = min(320, max(180, space))
                let previewX = onRight ? min(x + width + 6, size.width - previewWidth - 4) : max(4, x - previewWidth - 6)
                DayPreviewPanel(preview: preview)
                    .frame(width: previewWidth, height: max(200, size.height - 8))
                    .background(ThingsColor.backgroundContent)
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(ThingsColor.separator))
                    .shadow(color: ThingsColor.cardShadow, radius: 14, x: 0, y: 5)
                    .offset(x: previewX, y: 4)
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .leading)))
            }
            }
        }
    }

    /// Onder deze rasterhoogte past de editor niet in de dagkolommen.
    static let roomyGrid: CGFloat = 380

    /// De rand van het afspraakvenster: in Etiket een inktlijn (in Etiket donker gedempt), anders de haarlijn.
    static var detailEdge: Color {
        guard ThemeStore.shared.look == .etiket else { return ThingsColor.separator }
        return Etiket.isDonker ? ThingsColor.textTertiary : ThingsColor.textPrimary
    }

    /// De eerste van de drie dagkolommen onder het afspraakvenster: naast de aangeklikte dag (liefst links ervan,
    /// anders rechts), zodat die dag zichtbaar blijft; past dat niet (midden in een week van vijf), dan eroverheen.
    static func detailStart(index: Int, dayCount: Int) -> Int {
        index >= 3 ? index - 3 : (index + 3 < dayCount ? index + 1 : max(0, min(index - 1, dayCount - 3)))
    }

    /// Het afspraakvenster beslaat drie dagkolommen (`detailStart`); met minder dan drie dagen in beeld zo breed als
    /// past (hoogstens 680).
    static func detailFrame(index: Int, dayCount: Int, columnWidth: CGFloat, width: CGFloat) -> (x: CGFloat, width: CGFloat) {
        guard dayCount >= 3 else {
            let w = min(680, max(360, width - gutterWidth - 8))
            return (max(4, min(gutterWidth, width - w - 4)), min(w, width - 8))
        }
        let start = detailStart(index: index, dayCount: dayCount)
        let w = min(max(columnWidth * 3, 440), width - 8)
        return (max(4, min(gutterWidth + columnWidth * CGFloat(start), width - w - 4)), w)
    }

    /// Afspraken met tijd die deze kalenderdag raken (ook als ze over middernacht lopen).
    private func events(on day: Date, in all: [AgendaEvent]) -> [AgendaEvent] {
        let startOfDay = calendar.startOfDay(for: day)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? startOfDay
        return all.filter { !$0.isAllDay && $0.start < nextDay && $0.end > startOfDay }
    }

    // MARK: Kop

    @ViewBuilder private var header: some View {
        let look = ThemeStore.shared.look
        if look == .drukproef {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text("AGENDA").font(.werk(size: 11, weight: .medium)).foregroundStyle(ThingsColor.textPrimary)
                    Text(isDayMode ? "DAG" : "WEEK (N°\(days.first.map { DutchDate.isoWeek($0) } ?? 0))")
                        .font(.werk(size: 11))
                        .foregroundStyle(ThingsColor.textSecondary)
                    Spacer(minLength: 8)
                    calendarFilters
                }
                HStack(alignment: .center, spacing: 10) {
                    drukproefTitle
                        .font(.werk(size: 40, weight: .medium))
                        .tracking(-2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Spacer(minLength: 8)
                    AgendaNavButton(symbol: "chevron.left", label: "Vorige") { go(-1) }
                    AgendaNavButton(symbol: "chevron.right", label: "Volgende") { go(1) }
                    AgendaTodayButton { goToday() }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 10)
        } else if look == .karmijn {
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    KarmijnLabel(text: isDayMode ? "Agenda — \(DutchDate.weekdayShort(days.first ?? .now))"
                                 : "Agenda — week \(days.first.map { DutchDate.isoWeek($0) } ?? 0)")
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(splitTitle.days)
                            .font(.werkDisplay(size: 38))
                            .foregroundStyle(ThingsColor.textPrimary)
                            .displayTight(38)
                        Text(splitTitle.month)
                            .font(.werkSerif(size: 32, italic: true, bold: true))
                            .foregroundStyle(ThingsColor.running)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 10) {
                    calendarFilters
                    HStack(spacing: 8) {
                        AgendaNavButton(symbol: "chevron.left", label: "Vorige") { go(-1) }
                        AgendaNavButton(symbol: "chevron.right", label: "Volgende") { go(1) }
                        AgendaTodayButton { goToday() }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 8)
        } else if look == .wandklok {
            // Groot en vet zoals het horlogeblad, met een streeplabel eronder.
            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(titleParts.main)
                        .font(.werk(size: 22, weight: .bold))
                        .kerning(-0.6)
                        .foregroundStyle(ThingsColor.textPrimary)
                    if !titleParts.detail.isEmpty { DashLabel(text: titleParts.detail) }
                }
                .lineLimit(1)
                navigation(look)
                    .padding(.leading, 6)
                Spacer(minLength: 8)
                calendarFilters
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)
        } else if look == .tischsuper {
            HStack(spacing: 10) {
                navigation(look)
                SuperscriptTitle(title: titleParts.main, superscript: isDayMode ? "" : "\(splitTitle.days) \(shortMonth)")
                    .padding(.leading, 4)
                Spacer(minLength: 8)
                calendarFilters
                // De paginateller van het RT 20-blad: week van het jaar.
                ThemeParts.counter(weekCounter.week, weekCounter.total)
                    .padding(.leading, 8)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        } else if look == .telemetrie {
            // De kop van een besturingsscherm: de titel in oranje smalle kapitalen, het bereik als label eronder.
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(titleParts.main.uppercased())
                        .font(.werkNumbers(size: 22, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(ThingsColor.today)
                    if !titleParts.detail.isEmpty { HUDLabel(text: titleParts.detail) }
                }
                .lineLimit(1)
                navigation(look)
                    .padding(.leading, 4)
                Spacer(minLength: 8)
                calendarFilters
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 10)
        } else if look == .viertakt {
            // Zoals "V8 · Four-Stroke": een rood streepje erboven, de titel met een rode punt, het bereik in kapitalen.
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Rectangle().fill(ThingsColor.today).frame(width: 26, height: 3)
                    (Text("Agenda") + Text(" · ").foregroundColor(ThingsColor.today) + Text(titleParts.main))
                        .font(.werk(size: 22, weight: .semibold))
                        .kerning(-0.6)
                        .foregroundStyle(ThingsColor.textPrimary)
                    if !titleParts.detail.isEmpty { EngineLabel(text: titleParts.detail) }
                }
                .lineLimit(1)
                navigation(look)
                    .padding(.leading, 6)
                Spacer(minLength: 8)
                calendarFilters
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)
        } else if look == .etiket {
            // Het bereik als bijschrift met een streepje ervoor, "AGENDA" groot in smalle kapitalen eronder.
            HStack(alignment: .bottom, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    EtiketEyebrow(text: titleParts.detail.isEmpty ? titleParts.main : "\(titleParts.main) · \(titleParts.detail)")
                    Text("AGENDA").font(.werkPoster(size: 34)).foregroundStyle(ThingsColor.textPrimary)
                }
                .lineLimit(1)
                navigation(look)
                    .padding(.bottom, 3)
                Spacer(minLength: 8)
                calendarFilters
                    .padding(.bottom, 5)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)
        } else if look == .diskette {
            // De kop als op een drukproef: "Agenda" in de schreefletter met het bereik cursief in oranje erachter.
            HStack(alignment: .center, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Agenda").font(.werkTitle(size: 26)).foregroundStyle(ThingsColor.textPrimary)
                    Text(titleParts.main).font(.werkTitle(size: 26, italic: true)).foregroundStyle(ThingsColor.today)
                    if !titleParts.detail.isEmpty { DisketteLabel(text: titleParts.detail) }
                }
                .lineLimit(1)
                navigation(look)
                Spacer(minLength: 8)
                calendarFilters
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 10)
        } else if look == .principes {
            // Twee koppen naast elkaar met elk een regel erboven, zoals de affiche.
            HStack(alignment: .top, spacing: 14) {
                RuledHeading(text: titleParts.main).frame(width: 120)
                RuledHeading(text: "\(splitTitle.days) \(splitTitle.month)").frame(width: 170)
                navigation(look)
                    .padding(.top, 9)
                Spacer(minLength: 8)
                calendarFilters
                    .padding(.top, 13)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)
        } else {
            HStack(spacing: 10) {
                let buttonsFirst = look == .rekenmachine
                if buttonsFirst { navigation(look) }
                if look == .standaard {
                    Text(title)
                        .thingsFont(.heading)
                        .foregroundStyle(ThingsColor.textPrimary)
                        .monospacedDigit()
                } else if look == .rekenmachine {
                    // WEEK met het weeknummer in lcd-cijfers op een eigen schermpje.
                    LCDPanel(radius: 8) {
                        HStack(spacing: 8) {
                            Text("WEEK").font(.werk(size: 9)).tracking(0.9).foregroundStyle(ThemeParts.lcdLabel)
                            LCDDigits(text: "\(weekCounter.week)", size: 15)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                    }
                    .fixedSize()
                    if !titleParts.detail.isEmpty {
                        Text(titleParts.detail)
                            .font(.werk(size: 11.5))
                            .monospacedDigit()
                            .foregroundStyle(ThingsColor.textSecondary)
                            .lineLimit(1)
                    }
                } else {
                    // Vaste breedte (de breedste week of dag, onzichtbaar eronder): de knoppen ernaast blijven staan
                    // als je doorklikt, hoe breed de data ook zijn. In Glas is "Week 3" 70% groter.
                    ZStack(alignment: .leading) {
                        headerTitle(look, main: isDayMode ? "woensdag 28 september" : "Week 53",
                                    detail: isDayMode ? "" : "28 mmm – 28 mmm")
                            .hidden()
                        headerTitle(look, main: titleParts.main, detail: titleParts.detail)
                    }
                    .lineLimit(1)
                    .fixedSize()
                }
                if look == .spark { sparkTabs }
                if !buttonsFirst { navigation(look) }
                if look == .glas {
                    AgendaWheels(onDays: stepDays, dayPreview: dayPreview, onToday: goToday, onZoom: landZoom,
                                 zoomPreview: zoomPreview, zoomLimit: zoomLimit,
                                 onFit: { goToday(); fitRequest += 1 }, previewing: $wheelPreviewing)
                        .padding(.leading, 4)
                        .zIndex(1)
                }

                Spacer(minLength: 8)

                calendarFilters
            }
            .padding(.horizontal, 14)
            .padding(.vertical, look == .standaard ? 8 : 10)
        }
    }

    private func headerTitle(_ look: ThemeLook, main: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(main)
                .font(.werk(size: look == .glas ? 25.5 : 15,
                            weight: look == .spark ? .bold : (look == .wandklok || look == .sneeuwwitje ? .semibold : .medium)))
                .foregroundStyle(ThingsColor.textPrimary)
            if !detail.isEmpty {
                Text(detail)
                    .font(.werk(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(ThingsColor.textSecondary)
            }
        }
    }

    /// Spark: Week en Dag als de tabjes Smart en Classic, met een blauwe onderstreping.
    private var sparkTabs: some View {
        HStack(spacing: 16) {
            sparkTab("week", "Week")
            sparkTab("day", "Dag")
        }
        .padding(.leading, 4)
    }

    private func sparkTab(_ mode: String, _ label: String) -> some View {
        let isOn = agendaMode == mode
        return Button { agendaMode = mode } label: {
            Text(label)
                .font(.werk(size: 11.5, weight: .medium))
                .foregroundStyle(isOn ? ThingsColor.accent : ThingsColor.textPrimary)
                .padding(.vertical, 3)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(isOn ? ThingsColor.running : Color.clear).frame(height: 2).offset(y: 4)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func navigation(_ look: ThemeLook) -> some View {
        HStack(spacing: look == .standaard ? 2 : 6) {
            AgendaNavButton(symbol: "chevron.left", label: "Vorige") { go(-1) }
            if look == .tischsuper || look == .rekenmachine || look == .principes {
                AgendaNavButton(symbol: "chevron.right", label: "Volgende") { go(1) }
                AgendaTodayButton { goToday() }
            } else {
                AgendaTodayButton { goToday() }
                AgendaNavButton(symbol: "chevron.right", label: "Volgende") { go(1) }
            }
        }
    }

    /// Zichtbare agenda's aan/uit; dezelfde keuze staat in Voorkeuren › Agenda's. Een afspraak die je naar de kop
    /// sleept kan naar een andere agenda (EventDragLayer).
    private var calendarFilters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: ThemeStore.shared.look == .tischsuper || ThemeStore.shared.look == .principes ? 6 : 10) {
                // Alleen agenda's die in Voorkeuren aan staan zijn hier te kiezen.
                ForEach(service.calendars.filter { !disabledIDs.contains($0.id) }) { calendar in
                    calendarChip(calendar)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { chipsWidth = $0 }
        }
        // Zo breed als de agenda's samen, zolang er plek is; past het niet, dan scrollen met een verloop rechts.
        .frame(maxWidth: max(chipsWidth, 40))
        .modifier(MoreToTheRight())
        .fixedSize(horizontal: false, vertical: true)
        .reportFrame { eventDrag.filterFrame = $0 }
    }

    private func calendarChip(_ cal: AgendaCalendar) -> some View {
        let hidden = headerHiddenIDs.contains(cal.id)
        return Button {
            var ids = headerHiddenIDs
            if hidden { ids.remove(cal.id) } else { ids.insert(cal.id) }
            headerHiddenRaw = ids.sorted().joined(separator: ",")
        } label: {
            AgendaCalendarChip(title: cal.title, color: cal.color, hidden: hidden)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Agenda \(cal.title)")
        .accessibilityValue(hidden ? "verborgen" : "zichtbaar")
    }

    /// `allDay`: Glas zet de hele-dagafspraken naast de dag op deze regel.
    private func dayHeaderRow(_ days: [Date], allDay: [AgendaEvent] = []) -> some View {
        // Tischsuper: "UUR" onderaan de rij (geen oneindige hoogte, anders neemt de rij de helft van de agenda in).
        HStack(alignment: ThemeStore.shared.look == .tischsuper ? .bottom : .center, spacing: 0) {
            if ThemeStore.shared.look == .tischsuper {
                // Zoals MW en kHz boven de schaal van de platenspeler.
                Text("UUR")
                    .font(.werk(size: 9))
                    .tracking(0.5)
                    .foregroundStyle(ThingsColor.textSecondary)
                    .frame(width: gutterWidth - 10, alignment: .trailing)
                    .frame(width: gutterWidth, alignment: .leading)
                    .padding(.bottom, 6)
            } else {
                Color.clear.frame(width: gutterWidth, height: 1)
            }
            // Met een afspraak open: de dagen onder het venster grijs, een streep onder de dag van de afspraak.
            let opened = EventDetailStore.shared.presented.flatMap { presented in
                days.firstIndex { calendar.isDate($0, inSameDayAs: presented.day) }
            }
            let covered = opened.map { index -> Range<Int> in
                guard days.count >= 3 else { return 0..<0 }
                let start = Self.detailStart(index: index, dayCount: days.count)
                return start..<(start + 3)
            } ?? 0..<0
            ForEach(days.enumerated().map { ($0.offset, $0.element, columnID($0.element)) }, id: \.2) { index, day, _ in
                dayHeader(day, allDay: allDay)
                    .weekSlide(column: index)
                    .opacity(covered.contains(index) && index != opened ? 0.35 : 1)
                    .overlay(alignment: .bottom) {
                        if index == opened {
                            Rectangle().fill(ThingsColor.accent).frame(height: 3).padding(.horizontal, 6)
                                .accessibilityHidden(true)
                        }
                    }
            }
            Color.clear.frame(width: 4, height: 1)
        }
    }

    @ViewBuilder private func dayHeader(_ day: Date, allDay: [AgendaEvent] = []) -> some View {
        let isToday = calendar.isDateInToday(day)
        if ThemeStore.shared.look == .glas {
            HStack(spacing: 6) {
                AgendaDayHeader(weekday: DutchDate.weekdayShort(day), number: "\(calendar.component(.day, from: day))",
                                isToday: isToday)
                    .fixedSize()
                allDayChips(on: day, allDay)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 6)
        } else if ThemeStore.shared.look == .standaard {
            HStack(spacing: 6) {
                Text(DutchDate.weekdayShort(day))
                    .thingsFont(.upcomingWeekday)
                    .foregroundStyle(isToday ? ThingsColor.accent : ThingsColor.textSecondary)
                Text("\(calendar.component(.day, from: day))")
                    .font(.werk(size: 13, weight: .bold))
                    .foregroundStyle(isToday ? Color.white : ThingsColor.textPrimary)
                    .frame(minWidth: 22, minHeight: 22)
                    .background(Circle().fill(isToday ? ThingsColor.accent : .clear))
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 6)
        } else {
            AgendaDayHeader(weekday: DutchDate.weekdayShort(day), number: "\(calendar.component(.day, from: day))",
                            isToday: isToday)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 6)
        }
    }

    private func allDayRow(_ days: [Date], _ allDay: [AgendaEvent]) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Color.clear.frame(width: gutterWidth, height: 1)
            ForEach(days, id: \.self) { day in
                VStack(spacing: 2) { allDayChips(on: day, allDay) }
                    .padding(.horizontal, 2)
                    .frame(maxWidth: .infinity)
            }
            Color.clear.frame(width: 4, height: 1)
        }
        .padding(.bottom, 4)
    }

    /// De hele-dagafspraken van `day`; klikken opent ze, rechtermuisknop › Verwijderen.
    private func allDayChips(on day: Date, _ allDay: [AgendaEvent]) -> some View {
        ForEach(allDay.filter { $0.start < dayEnd(day) && $0.end > calendar.startOfDay(for: day) }) { event in
            AllDayChip(title: event.title, color: event.color)
                .contentShape(Rectangle())
                .onTapGesture { PanelStore.shared.open(.event(event)) }
                .contextMenu {
                    if EventDeletion.canDelete(event) {
                        Button("Verwijderen", role: .destructive) {
                            EventDeletion.request(event, pending: $pendingDelete, appState: appState)
                        }
                    }
                }
        }
    }

    private func hourGutter(_ hourHeight: CGFloat, showsNow: Bool = false) -> some View {
        let look = ThemeStore.shared.look
        let ruler = look == .wandklok || look == .tischsuper
        return VStack(spacing: 0) {
            ForEach(startHour..<endHour, id: \.self) { hour in
                Text(Self.hourLabel(hour, look: look))
                    .font(Self.hourFont(look))
                    .foregroundStyle(look == .tischsuper ? ThingsColor.textSecondary
                                     : (look == .wandklok ? ThingsColor.textPrimary : ThingsColor.textTertiary))
                    .monospacedDigit()
                    .frame(width: gutterWidth - (ruler ? 16 : 6), height: hourHeight,
                           alignment: look == .drukproef ? .topLeading : .topTrailing)
                    .padding(.leading, look == .drukproef ? 8 : 0)
                    .frame(width: gutterWidth - (ruler ? 10 : 6), alignment: .leading)
                    .offset(y: look == .drukproef ? 4 : -6)
                    .id("hour-\(hour)")
            }
        }
        .frame(width: gutterWidth, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            if ruler { HourRuler(hours: endHour - startHour, hourHeight: hourHeight) }
        }
        .overlay(alignment: .topLeading) {
            // Puls: hoe laat het is, in een rood labeltje op de liniaal bij de lijn van nu.
            if look == .puls && showsNow {
                TimelineView(.periodic(from: .now, by: 30)) { timeline in
                    let hours = timeline.date.timeIntervalSince(Calendar.current.startOfDay(for: timeline.date)) / 3600
                        - Double(startHour)
                    if hours >= 0, hours <= Double(endHour - startHour) {
                        Text(DutchDate.time(timeline.date))
                            .font(.werkNumbers(size: 10.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 6)
                            .frame(height: 18)
                            .background(Capsule().fill(Puls.redLabel))
                            .frame(width: gutterWidth - 4, alignment: .trailing)
                            .offset(y: CGFloat(hours) * hourHeight - 9)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    private static func hourLabel(_ hour: Int, look: ThemeLook) -> String {
        switch look {
        case .wandklok, .rekenmachine, .principes, .telemetrie: String(format: "%02d", hour)
        case .tischsuper: "\(hour)"
        default: String(format: "%02d:00", hour)
        }
    }

    private static func hourFont(_ look: ThemeLook) -> Font {
        switch look {
        case .wandklok: .werk(size: 11.5)
        case .telemetrie: .werkNumbers(size: 12, weight: .medium)
        case .drukproef, .karmijn: .werk(size: 10)
        case .standaard: .werk(size: ThingsTextStyle.metadata.size)
        default: .werk(size: 11)
        }
    }

    // MARK: Acties

    /// Scrolt mee als een kaart of afspraak bij de boven- of onderrand hangt (niet boven de agendafilters).
    private func autoScroll(_ proxy: ScrollViewProxy) async {
        guard (drag.isDragging && drag.region == .agenda) || eventDrag.isDragging else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(160))
            guard drag.isDragging || eventDrag.isDragging else { return }
            if eventDrag.isDragging {
                // Na het scrollen staat er een andere tijd onder de muis.
                eventDrag.refresh()
                if eventDrag.overCalendars || eventDrag.isOutside { continue }
            }
            let y = eventDrag.isDragging ? eventDrag.pointer.y : drag.pointer.y
            let viewport = drag.agenda.scrollViewport
            var hour = scrollHour
            if y < viewport.minY + 36 {
                hour = max(startHour, scrollHour - 1)
            } else if y > viewport.maxY - 36 {
                hour = min(endHour - 1, scrollHour + 1)
            }
            if hour != scrollHour {
                scrollHour = hour
                withAnimation(.linear(duration: 0.16)) { proxy.scrollTo("hour-\(hour)", anchor: .top) }
            }
        }
    }

    private func schedule(_ draft: ScheduleDraft, title: String, calendarID: String) {
        do {
            try service.createEvent(title: title, start: draft.start, end: draft.end, calendarID: calendarID)
            appState.showToast("Ingepland: \(title)")
            drag.draft = nil
        } catch {
            appState.showToast("Inplannen mislukt: \(error.localizedDescription)")
        }
    }
}

/// Zet de vergrote agenda (over het board en Tijd schrijven) aan en uit. Een eigen onderdeel: alleen dit knopje leest
/// de stand, anders bouwde omschakelen de hele agenda opnieuw op (~55 ms, net bij het begin van de beweging).
private struct AgendaEnlargeButton: View {
    var body: some View {
        let store = EventDetailStore.shared
        let symbol = store.enlarged ? "arrow.up.right.and.arrow.down.left" : "arrow.down.left.and.arrow.up.right"
        Button { AgendaResize.shared.toggle() } label: {
            if ThemeStore.shared.look == .etiket {
                EtiketKey(symbol: symbol, size: 24)
            } else {
                Image(systemName: symbol)
                    .font(.werk(size: 11, weight: .semibold))
                    .foregroundStyle(ThingsColor.textSecondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
        }
        .iconHover()
        .buttonStyle(.plain)
        .accessibilityLabel(store.enlarged ? "Verkleinen" : "Vergroten")
    }
}

// MARK: - Stap 3: popover

/// Bevestigingspopover van een concept-afspraak. Leest zelf `drag.draft`, zodat de agenda eromheen niet bij elke
/// muisbeweging opnieuw wordt opgebouwd.
private struct ScheduleConfirmLayer: View {
    let onSchedule: (ScheduleDraft, String, String) -> Void

    @Environment(DragCoordinator.self) private var drag

    private var agendaSize: CGSize { drag.agenda.frame.size }

    private var draftFrame: CGRect { drag.draftFrame }

    var body: some View {
        confirmPopover
            .animation(.easeOut(duration: 0.18), value: drag.draft?.step)
    }

    @ViewBuilder private var confirmPopover: some View {
        if let draft = drag.draft, draft.step == .confirm, draftFrame != .zero {
            ScheduleConfirmView(todoTitle: draft.todoTitle, start: draft.start, end: draft.end,
                                onCancel: { drag.draft = nil },
                                onSchedule: { title, calendarID in onSchedule(draft, title, calendarID) })
                .padding(14)
                .frame(width: popoverWidth)
                .background(
                    RoundedRectangle(cornerRadius: ThingsMetrics.cardRadius, style: .continuous)
                        .fill(ThingsColor.backgroundContent)
                        .shadow(color: ThingsColor.cardShadow, radius: 12, x: 0, y: 4)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: ThingsMetrics.cardRadius, style: .continuous)
                        .strokeBorder(ThingsColor.separator, lineWidth: 1)
                )
                .offset(popoverOffset)
                .transition(.scale(scale: 0.96).combined(with: .opacity))
        }
    }

    /// Rechts van de kolom; links als er rechts geen ruimte is (do/vr). Boven- of onderaan verankerd,
    /// zodat de popover binnen beeld blijft.
    private var popoverOffset: CGSize {
        let fitsRight = draftFrame.maxX + 8 + popoverWidth + 8 <= agendaSize.width
        var x = fitsRight ? draftFrame.maxX + 8 : draftFrame.minX - 8 - popoverWidth
        x = max(8, min(x, agendaSize.width - popoverWidth - 8))

        var y = draftFrame.minY
        if y + popoverHeightEstimate > agendaSize.height - 8 {
            y = draftFrame.maxY - popoverHeightEstimate
        }
        y = max(8, min(y, max(8, agendaSize.height - popoverHeightEstimate - 8)))
        return CGSize(width: x, height: y)
    }
}

// MARK: - Dagkolom

extension EnvironmentValues {
    /// De dagkolom staat in de maandagenda (voor de landing van een nieuwe afspraak).
    @Entry var inMonthAgenda = false
}

struct DayColumn: View {
    let day: Date
    let events: [AgendaEvent]
    let startHour: Int
    let endHour: Int
    let hourHeight: CGFloat
    let dayEnd: Date
    let onTapEvent: (AgendaEvent) -> Void
    /// Vasthouden en slepen over een leeg stuk van de kolom: begin- en eindtijd van een nieuwe afspraak.
    var onCreate: ((Date, Date) -> Void)?
    /// Afspraken optillen en verslepen (alleen in de week- en dagagenda).
    var eventDrag: EventDrag?

    @Environment(DragCoordinator.self) private var drag
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Environment(\.inMonthAgenda) private var inMonthAgenda
    private let calendar = Calendar.current
    /// Begin van deze dag en van de volgende (één keer, niet per afspraak per weergave).
    private let startOfDay: Date
    private let nextDay: Date
    /// Waar een gesleepte mail boven de kolom hangt (voor het stippelblok).
    @State private var mailHoverY: CGFloat?
    /// Een afspraak die na een vraag weg moet (herhalend of met deelnemers; rechtermuisknop › Verwijderen).
    @State private var pendingDelete: AgendaEvent?
    /// Het tijdvak dat je nu met de muis opspant.
    @State private var createRange: (start: Date, end: Date)?
    /// Valt terug als het slepen van een afspraak zonder einde stopt (dan gaat alles terug).
    @GestureState private var eventGestureActive = false

    /// Verplaatsing van een herhalende afspraak die nog op de keuze "alleen deze / ook volgende" wacht.
    private struct PendingMove: Identifiable {
        let event: AgendaEvent
        let calendar: AgendaCalendar
        var id: String { event.id }
    }
    @State private var pendingMove: PendingMove?

    // Expliciet, omdat de privé-eigenschappen de automatische init buiten dit bestand verbergen
    // (ook de Maandagenda gebruikt deze kolom).
    init(day: Date, events: [AgendaEvent], startHour: Int, endHour: Int, hourHeight: CGFloat,
         dayEnd: Date, onTapEvent: @escaping (AgendaEvent) -> Void, onCreate: ((Date, Date) -> Void)? = nil,
         eventDrag: EventDrag? = nil) {
        self.day = day
        self.events = events
        self.startHour = startHour
        self.endHour = endHour
        self.hourHeight = hourHeight
        self.dayEnd = dayEnd
        self.onTapEvent = onTapEvent
        self.onCreate = onCreate
        self.eventDrag = eventDrag
        let start = Calendar.current.startOfDay(for: day)
        startOfDay = start
        nextDay = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start
    }

    private var totalHeight: CGFloat { hourHeight * CGFloat(endHour - startHour) }

    private func addToTimeList(_ event: AgendaEvent) {
        if TimerService.addCalendarEvent(event, in: modelContext) != nil {
            appState.showToast("Afspraak toegevoegd aan Tijd schrijven")
        } else {
            appState.showToast("Deze afspraak staat al in Tijd schrijven")
        }
    }

    private func minutes(_ date: Date) -> Int {
        // Afspraken van eerdere/latere dagen worden tot deze dag begrensd.
        let clamped = min(max(date, startOfDay), nextDay)
        return Int(clamped.timeIntervalSince(startOfDay) / 60)
    }

    private func y(_ date: Date) -> CGFloat {
        CGFloat(minutes(date) - startHour * 60) / 60 * hourHeight
    }

    var body: some View {
        // Alleen de breedte uit de GeometryReader; de plek in het venster (die bij elk scrollbeeld verandert) komt uit een
        // apart achtergrondje, anders wordt de hele kolom bij het scrollen steeds opnieuw opgebouwd.
        GeometryReader { geo in
            let width = geo.size.width
            // Tijdens groter of kleiner worden alleen het raster (`AgendaResize`). Hier en niet in de agenda: dan
            // hoeft alleen de kolom opnieuw, niet de hele agenda (met het ophalen van de afspraken).
            let events = AgendaResize.shared.resizing ? [] : self.events
            let layout = EventLayout.assign(events.map { ($0.start, $0.end) })

            ZStack(alignment: .topLeading) {
                hourLines
                    .contentShape(Rectangle())
                    .gesture(createGesture)

                ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                    let slot = layout[index]
                    let top = max(0, y(event.start))
                    let bottom = min(totalHeight, y(event.end))
                    let laneWidth = width / CGFloat(slot.laneCount)
                    if bottom > top {
                        let draggable = eventDrag != nil && EventDrag.canDrag(event)
                        let height = max(18, bottom - top - 1)
                        EventBlock(event: event, height: EventBlock.room(height))
                            .frame(width: max(0, laneWidth * CGFloat(slot.span) - 3), height: height)
                            .eventLanding(title: event.title, start: event.start, accent: ThingsColor.running,
                                          radius: AgendaLook.eventRadius, inMonth: inMonthAgenda)
                            .weekSlide(column: (calendar.component(.weekday, from: day) + 5) % 7, seed: event.id.hashValue)
                            .landFromBehind(depth: Double(top / max(1, totalHeight)),
                                            column: (calendar.component(.weekday, from: day) + 5) % 7)
                            .eventHoverCard(event, enabled: eventDrag?.preview == nil && !isOpened(event))
                            .overlay { if isOpened(event) { openedRing } }
                            .overlay { if draggable { resizeEdges(event, height: height) } }
                            .opacity(eventDrag?.isLifted(event) == true ? 0.3 : 1)
                            .offset(x: laneWidth * CGFloat(slot.lane) + 1.5, y: top)
                            .gesture(eventGesture(event, mode: .move), including: draggable ? .all : .none)
                            // Klikken opent de details; "Tijd schrijven" zit in het contextmenu en in het detailpaneel.
                            // (Het kaartje gaat dicht via `enabled`: een eigen tik in dat kaartje won van deze en blokkeerde het openen.)
                            .onTapGesture {
                                EventHoverState.shared.event = nil
                                onTapEvent(event)
                            }
                            .modifier(OpenInTestMode(title: event.title) { onTapEvent(event) })
                            .contextMenu {
                                if !Klantversie.aan {
                                    Button("Toevoegen aan Tijd schrijven") { addToTimeList(event) }
                                }
                                moveMenu(for: event)
                                if EventDeletion.canDelete(event) {
                                    Divider()
                                    Button("Verwijderen", role: .destructive) {
                                        EventDeletion.request(event, pending: $pendingDelete, appState: appState)
                                    }
                                }
                            }
                    }
                }

                if let preview = eventDrag?.preview {
                    liftedPreview(preview, width: width)
                }

                if let slot = drag.agendaSlot, slot.day == day {
                    slotPreview(slot, width: width)
                }

                if let range = pendingRange {
                    let top = y(range.start)
                    let bottom = y(range.end)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(ThingsColor.accent.opacity(0.22))
                        .overlay(alignment: .topLeading) {
                            Text("\(DutchDate.time(range.start))–\(DutchDate.time(range.end))")
                                .font(.werk(size: 10))
                                .monospacedDigit()
                                .foregroundStyle(ThingsColor.accent)
                                .padding(4)
                        }
                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(ThingsColor.accent.opacity(0.6)))
                        .frame(width: max(0, width - 4), height: max(8, bottom - top))
                        .offset(x: 2, y: top)
                        .allowsHitTesting(false)
                }

                if let y = mailHoverY {
                    slotPreview(AgendaSlot(day: day, start: slotStart(forY: y)), width: width)
                }

                if let draft = drag.draft, draft.day == day {
                    // Alleen de week- en dagagenda (met `onCreate`) heeft de bevestigingspopover.
                    DraftBlock(draft: draft, hourHeight: hourHeight, dayEnd: dayEnd, reportsFrame: onCreate != nil)
                        .frame(width: max(0, width - 4), height: draftHeight(draft))
                        .offset(x: 2, y: y(draft.start))
                }

                if calendar.isDateInToday(day) {
                    nowLine(width: width)
                }
            }
            .frame(width: width, height: totalHeight, alignment: .topLeading)
            .eventDeletionDialog($pendingDelete)
            .animation(.easeOut(duration: 0.18), value: drag.draft?.step)
            .onChange(of: eventGestureActive) { _, active in
                if !active { eventDrag?.cancel() }
            }
            .onDrop(of: [.gmailMessage], delegate: MailDropDelegate(hoverY: $mailHoverY, perform: handleMailDrop))
            // Slepen afgebroken (Esc): de plek op de agenda verdwijnt ook, alsof er niets is gebeurd.
            .onChange(of: MailDragState.shared.isDragging) { _, dragging in if !dragging { mailHoverY = nil } }
        }
        .frame(height: totalHeight)
        .background(
            GeometryReader { frame in
                Color.clear.preference(key: DayFrameKey.self, value: [day: frame.frame(in: .main)])
            }
        )
        .overlay(alignment: .leading) {
            Rectangle().fill(ThingsColor.separator).frame(width: 1)
        }
        .confirmationDialog(
            "Herhalende afspraak",
            isPresented: Binding(get: { pendingMove != nil }, set: { if !$0 { pendingMove = nil } }),
            titleVisibility: .visible,
            presenting: pendingMove
        ) { move in
            Button("Alleen deze afspraak") { perform(move, thisAndFuture: false) }
            Button("Deze en alle volgende") { perform(move, thisAndFuture: true) }
            Button("Annuleer", role: .cancel) {}
        } message: { move in
            Text("\"\(move.event.title)\" verplaatsen naar \(move.calendar.title).")
        }
    }

    // MARK: Een afspraak verslepen

    /// Het hele blok (andere tijd of dag) of een rand (begin of eind). De kaart "Verplaatsen naar" bij de
    /// agendafilters en de vraag bij herhalende afspraken regelt `EventDrag`.
    private func eventGesture(_ event: AgendaEvent, mode: EventDrag.Mode) -> some Gesture {
        DragGesture(minimumDistance: mode == .move ? 3 : 1, coordinateSpace: .main)
            .updating($eventGestureActive) { _, active, _ in active = true }
            .onChanged { value in
                guard let eventDrag else { return }
                if !eventDrag.isDragging {
                    eventDrag.begin(event, mode: mode, column: day, location: value.startLocation, geometry: drag.agenda)
                }
                eventDrag.update(value.location)
                (mode == .move ? NSCursor.closedHand : NSCursor.resizeUpDown).set()
            }
            .onEnded { value in
                eventDrag?.end(value.location)
                NSCursor.arrow.set()
            }
    }

    /// Grepen op de boven- en onderrand, alleen waar het echte begin of einde in deze kolom valt.
    /// De afspraak die nu in het detailvenster open staat (die krijgt een inktrand).
    private func isOpened(_ event: AgendaEvent) -> Bool {
        guard case .existing(let shown) = EventDetailStore.shared.presented?.target else { return false }
        return shown.id == event.id && calendar.isDate(EventDetailStore.shared.presented?.day ?? .distantPast, inSameDayAs: day)
    }

    private var openedRing: some View {
        let radius: CGFloat = ThemeStore.shared.look == .etiket ? 0 : 6
        return RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(ThingsColor.textPrimary, lineWidth: 2)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    @ViewBuilder private func resizeEdges(_ event: AgendaEvent, height: CGFloat) -> some View {
        let grip = min(6, height / 4)
        VStack(spacing: 0) {
            if event.start >= startOfDay {
                edge(grip).gesture(eventGesture(event, mode: .start)).accessibilityLabel("Begintijd aanpassen")
            }
            Spacer(minLength: 0)
            if event.end <= nextDay {
                edge(grip).gesture(eventGesture(event, mode: .end)).accessibilityLabel("Eindtijd aanpassen")
            }
        }
    }

    private func edge(_ height: CGFloat) -> some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { NSCursor.resizeUpDown.set() } else if eventDrag?.isDragging != true { NSCursor.arrow.set() }
            }
    }

    /// Het opgetilde blok op de plek waar het komt te staan, over de volle breedte van de kolom.
    @ViewBuilder private func liftedPreview(_ event: AgendaEvent, width: CGFloat) -> some View {
        let startOfDay = calendar.startOfDay(for: day)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? startOfDay
        if event.start < nextDay, event.end > startOfDay {
            let top = max(0, y(event.start))
            let bottom = min(totalHeight, y(event.end))
            if bottom > top {
                EventBlock(event: event, isLifted: true)
                    .frame(width: max(0, width - 4), height: max(18, bottom - top - 1))
                    .scaleEffect(1.02)
                    .shadow(color: Color.black.opacity(0.28), radius: 10, x: 0, y: 6)
                    .offset(x: 2, y: top)
                    .transition(.scale(scale: 0.98).combined(with: .opacity))
                    .animation(.spring(response: 0.16, dampingFraction: 0.86), value: event.start)
                    .animation(.spring(response: 0.16, dampingFraction: 0.86), value: event.end)
                    .allowsHitTesting(false)
                    .zIndex(3)
            }
        }
    }

    // MARK: Een afspraak opspannen

    /// Het tijdvak dat nu getoond wordt: wat je opspant, of de nieuwe afspraak waarvan het formulier openstaat.
    private var pendingRange: (start: Date, end: Date)? {
        if let createRange { return createRange }
        if onCreate != nil, let presented = EventDetailStore.shared.presented,
           calendar.isDate(presented.day, inSameDayAs: day), case .new(let start, let end) = presented.target {
            return (start, end)
        }
        return nil
    }

    private func time(forY y: CGFloat, roundUp: Bool) -> Date {
        let raw = Double(startHour * 60) + Double(y / hourHeight) * 60
        let snapped = roundUp ? (raw / 15).rounded(.up) * 15 : (raw / 15).rounded(.down) * 15
        let clamped = min(max(snapped, Double(startHour * 60)), Double(endHour * 60))
        return calendar.startOfDay(for: day).addingTimeInterval(clamped * 60)
    }

    private func range(from a: CGFloat, to b: CGFloat) -> (start: Date, end: Date) {
        let start = time(forY: min(a, b), roundUp: false)
        var end = time(forY: max(a, b), roundUp: true)
        if end <= start { end = min(start.addingTimeInterval(15 * 60), dayEndLimit) }
        return (start, end)
    }

    private var dayEndLimit: Date {
        calendar.startOfDay(for: day).addingTimeInterval(Double(endHour * 60) * 60)
    }

    private var createGesture: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .local)
            .onChanged { value in
                guard onCreate != nil else { return }
                createRange = range(from: value.startLocation.y, to: value.location.y)
            }
            .onEnded { value in
                defer { createRange = nil }
                guard let onCreate else { return }
                let result = range(from: value.startLocation.y, to: value.location.y)
                guard result.end > result.start else { return }
                onCreate(result.start, result.end)
            }
    }

    // MARK: Een mail op de agenda laten vallen

    /// Begin van het kwartier onder de muis, binnen de zichtbare uren.
    private func slotStart(forY y: CGFloat) -> Date {
        let raw = Double(startHour * 60) + Double(y / hourHeight) * 60
        let snapped = (raw / 15).rounded(.down) * 15
        let clamped = min(max(snapped, Double(startHour * 60)), Double(endHour * 60 - 15))
        return calendar.startOfDay(for: day).addingTimeInterval(clamped * 60)
    }

    /// De mail wordt een kaart in de Inbox (de mail blijft in Gmail staan) en loopt dan door dezelfde stappen als een
    /// kaart die je op de agenda sleept: eindtijd kiezen en bevestigen.
    private func handleMailDrop(y: CGFloat, providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.gmailMessage.identifier) }) else {
            return false
        }
        MailDragState.shared.noteDropped()
        let start = slotStart(forY: y)
        let end = Scheduling.defaultEnd(start: start, dayEnd: dayEnd)
        let day = day
        provider.loadDataRepresentation(forTypeIdentifier: UTType.gmailMessage.identifier) { data, _ in
            guard let data, let payload = try? JSONDecoder().decode(GmailDragPayload.self, from: data) else { return }
            Task { @MainActor in
                guard let card = await GmailSession.shared.importDropped(payload, column: .inbox, archive: false,
                                                                         context: modelContext, appState: appState) else { return }
                drag.draft = ScheduleDraft(cardID: card.id, todoTitle: card.title, day: day,
                                           start: start, end: end, step: .end)
            }
        }
        return true
    }

    // MARK: Verplaatsen naar een andere agenda

    /// Alleen agenda's waarin je mag schrijven, behalve de agenda waar de afspraak al in staat.
    @ViewBuilder private func moveMenu(for event: AgendaEvent) -> some View {
        let targets = CalendarService.shared.writableCalendars.filter { $0.id != event.calendarID }
        if !targets.isEmpty {
            Menu("Verplaats naar agenda") {
                ForEach(targets) { target in
                    Button(target.title) {
                        if event.isRecurring {
                            pendingMove = PendingMove(event: event, calendar: target)
                        } else {
                            perform(PendingMove(event: event, calendar: target), thisAndFuture: false)
                        }
                    }
                }
            }
        }
    }

    private func perform(_ move: PendingMove, thisAndFuture: Bool) {
        do {
            try CalendarService.shared.moveEvent(move.event, toCalendarID: move.calendar.id, thisAndFuture: thisAndFuture)
            appState.showToast("\"\(move.event.title)\" staat nu in \(move.calendar.title)")
        } catch {
            appState.showToast("Verplaatsen mislukt: \(error.localizedDescription)", seconds: 6)
        }
    }

    private func draftHeight(_ draft: ScheduleDraft) -> CGFloat {
        max(CGFloat(draft.end.timeIntervalSince(draft.start) / 3600) * hourHeight, 12)
    }

    private var hourLines: some View {
        VStack(spacing: 0) {
            ForEach(startHour..<endHour, id: \.self) { _ in
                VStack(spacing: 0) {
                    Rectangle().fill(ThingsColor.separator).frame(height: 1)
                    Spacer(minLength: 0)
                }
                .frame(height: hourHeight)
            }
        }
        .allowsHitTesting(false)
    }

    /// Gestippeld voorbeeldblok van 1 uur terwijl je een kaart boven de dagkolom houdt.
    private func slotPreview(_ slot: AgendaSlot, width: CGFloat) -> some View {
        let end = slot.start.addingTimeInterval(3600)
        return RoundedRectangle(cornerRadius: 4, style: .continuous)
            .strokeBorder(ThingsColor.accent, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(ThingsColor.accent.opacity(0.08)))
            .overlay(alignment: .topLeading) {
                Text(DutchDate.range(slot.start, end))
                    .thingsFont(.tag)
                    .foregroundStyle(ThingsColor.accent)
                    .monospacedDigit()
                    .padding(5)
            }
            .frame(width: max(0, width - 4), height: hourHeight)
            .offset(x: 2, y: y(slot.start))
            .allowsHitTesting(false)
    }

    private func nowLine(width: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let position = y(timeline.date)
            let line = AgendaLook.nowLine
            if position >= 0 && position <= totalHeight {
                let mark = NowMarker.size
                ZStack(alignment: .leading) {
                    Rectangle().fill(line.color).frame(height: line.thickness)
                        .shadow(color: ThemeStore.shared.look == .puls ? line.color.opacity(0.6) : .clear, radius: 5)
                    NowMarker(color: line.color).offset(x: -mark / 2)
                }
                .frame(width: width)
                .offset(y: position - mark / 2)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Afspraak

private struct BlockShadow: ViewModifier {
    let color: Color?
    let radius: CGFloat
    let y: CGFloat
    func body(content: Content) -> some View {
        if let color { content.shadow(color: color, radius: radius, y: y) } else { content }
    }
}

private struct BlockHelp: ViewModifier {
    let text: String?
    func body(content: Content) -> some View {
        if let text { content.help(text) } else { content }
    }
}

/// Testmodus: `-eventEditorOpen "<titel>"` opent die afspraak (om te bekijken zonder muis). Alleen dan een taak bij de
/// afspraak: elke taak kost tijd bij het bladeren naar een andere week.
private struct OpenInTestMode: ViewModifier {
    static let wanted = TestMode.isOn ? UserDefaults.standard.string(forKey: "eventEditorOpen") : nil
    let title: String
    let open: () -> Void

    func body(content: Content) -> some View {
        if Self.wanted == title {
            content.task {
                try? await Task.sleep(for: .seconds(2))
                if EventDetailStore.shared.presented == nil { open() }
            }
        } else {
            content
        }
    }
}

private struct TextShadow: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.shadow(color: .black.opacity(0.35), radius: 1, y: 0.5) } else { content }
    }
}

struct EventBlock: View {
    let event: AgendaEvent
    /// Opgetild tijdens het slepen: dekkend, en de tijd staat er ook bij een kort blok bij.
    var isLifted = false
    /// De hoogte van het blok, als die vastligt: wat er niet in past (de tijd, een tweede regel) valt weg in plaats van
    /// over de afspraak eronder te lopen.
    var height: CGFloat?

    /// De hoogte afgerond op wat erin past: zo blijft een blok bij vergroten of zoomen hetzelfde (en wordt het niet
    /// bij elk beeld opnieuw opgebouwd) tot er een regel bij kan of af moet.
    static func room(_ height: CGFloat) -> CGFloat { height < 34 ? 0 : height < 47 ? 34 : 47 }

    @AppStorage(SettingsKey.eventOpacity) private var opacity = EventStyle.defaultOpacity
    @AppStorage(SettingsKey.glasEventOpacity) private var glasOpacity = 1.0
    @AppStorage(SettingsKey.glasEventStyle) private var glasStyle = "agenda"
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        // Korter dan 1 uur: alleen titel. Langer: titel + tijd.
        let room = height ?? .infinity
        // Ruimte: 8 rand, 13 per regel titel, 13 voor de tijd.
        let isShort = event.end.timeIntervalSince(event.start) < 3600 || room < 34
        let titleLines = isShort || room < 47 ? 1 : 2
        let look = ThemeStore.shared.look
        let dark = colorScheme == .dark
        let solid = AgendaLook.solidEvents
        // Puls: wat nu bezig is staat vol in de kleur van de agenda, met zwarte letters; wat voorbij is wordt zachter.
        let now = Date()
        let pulsNow = look == .puls && event.start <= now && event.end > now
        let pulsPast = look == .puls && event.end <= now && !isLifted
        // Glaskaart: wit matglas met een afgeronde streep in de kleur, gewone letters.
        let glasCard = look == .glas && glasStyle == "glaskaart"
        // Agenda (zoals Apple Agenda): lichte tint, volle streep links, letters in een donkere tint van de kleur.
        let glasTint = look == .glas && glasStyle == "agenda"
        let glas = look == .glas && !glasCard && !glasTint
        let tintInk = GlasEventPalette.ink(GlasEventPalette.color(for: event.color), dark: dark)
        let text: (primary: Color, secondary: Color) = glasCard
            ? (ThingsColor.textPrimary, ThingsColor.textSecondary)
            : glasTint
            ? (tintInk, tintInk.opacity(0.78))
            : glas
            ? (Color.white, Color.white.opacity(0.85))
            : pulsNow
            ? (Color.black, Color.black.opacity(0.62))
            : (look == .standaard || solid
                ? EventStyle.textColors(on: event.color, opacity: solid ? 1 : opacity, dark: dark)
                : (ThingsColor.textPrimary, ThingsColor.textSecondary))
        let shape = RoundedRectangle(cornerRadius: AgendaLook.eventRadius, style: .continuous)
        HStack(spacing: 0) {
            if look == .standaard {
                Rectangle().fill(event.color).frame(width: 3)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    switch look {
                    case .wandklok, .sneeuwwitje:
                        Circle().fill(event.color).frame(width: 6, height: 6)
                    case .spark:
                        RoundedRectangle(cornerRadius: 1.5).fill(event.color).frame(width: 3, height: 11)
                    case .viertakt:
                        // Het streepje van de legenda in de kleur van de agenda.
                        Rectangle().fill(event.color).frame(width: 10, height: 2)
                    default:
                        EmptyView()
                    }
                    if isShort && isLifted {
                        Text("\(DutchDate.range(event.start, event.end))  \(event.title)")
                            .monospacedDigit()
                            .lineLimit(1)
                    } else {
                        Text(event.title)
                            .lineLimit(titleLines)
                    }
                }
                .font(look == .standaard ? .werk(size: ThingsTextStyle.tag.size, weight: .medium)
                      : .werk(size: 11, weight: look == .tischsuper || look == .drukproef ? .medium : .semibold))
                .foregroundStyle(text.primary)
                if !isShort {
                    Text(DutchDate.range(event.start, event.end))
                        .font(.werk(size: 10))
                        .foregroundStyle(text.secondary)
                        .monospacedDigit()
                        .padding(.leading, look == .spark ? 8 : 0)
                }
            }
            // Glas: witte letters op volle kleur, met een korte slagschaduw zodat ze ook op geel leesbaar blijven. (Alleen
            // daar: een doorzichtige schaduw kost net zoveel als een echte.)
            .modifier(TextShadow(on: glas))
            // De tekst schuift mee met de kleurstaaf (die nu 4 van de rand staat).
            .padding(.leading, glasCard ? 5 : (glasTint ? 5 : 0))
            .padding(.horizontal, look == .standaard ? 5 : 7)
            .padding(.vertical, look == .standaard ? 2 : 4)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        .background {
            switch look {
            case .standaard:
                event.color.opacity(opacity)
            case .glas where glasCard:
                shape.fill(dark ? Color.white.opacity(0.1) : Color.white.opacity(0.86))
                    .overlay(shape.strokeBorder(dark ? Color.white.opacity(0.1) : Color.black.opacity(0.06), lineWidth: 1))
                    .overlay(alignment: .leading) {
                        Capsule().fill(GlasEventPalette.color(for: event.color))
                            .frame(width: 3)
                            .padding(.vertical, 3)
                            .padding(.leading, 3)
                    }
            case .glas where glasTint:
                let color = GlasEventPalette.color(for: event.color)
                // Een ronde kleurstaaf binnen de ronde hoek (zoals op de iPhone), geen rechte rand die eruit steekt.
                shape.fill(color.opacity(dark ? 0.28 : 0.16))
                    .overlay(alignment: .leading) {
                        Capsule().fill(color).frame(width: 3).padding(.vertical, 4).padding(.leading, 4)
                    }
            case .glas:
                // De kleuren die achter de glaskaart van de site langs drijven, vol (dekking instelbaar).
                shape.fill(GlasEventPalette.color(for: event.color).opacity(isLifted ? 1 : glasOpacity))
            case .wandklok:
                shape.fill(event.color.opacity(dark ? 0.2 : 0.11))
                    .overlay(shape.strokeBorder(event.color.opacity(0.35), lineWidth: 1))
            case .sneeuwwitje:
                shape.fill(ThingsColor.cardBackground)
                    .overlay(shape.strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
                    .shadow(color: ThingsColor.cardShadow, radius: 6, y: 3)
            case .tischsuper:
                shape.fill(event.color.opacity(dark ? 0.3 : 0.22))
            case .spark:
                shape.fill(event.color.opacity(dark ? 0.2 : 0.12))
            case .principes, .rekenmachine, .drukproef, .karmijn:
                shape.fill(event.color)
            case .telemetrie:
                // Een getinte strook met links een volle streep in de kleur van de agenda.
                Rectangle().fill(event.color.opacity(dark ? 0.24 : 0.13))
                    .overlay(alignment: .leading) { Rectangle().fill(event.color).frame(width: 2) }
            case .viertakt:
                // Een wit kaartje met een zachte schaduw, zoals de panelen naast de motor.
                shape.fill(ThingsColor.cardBackground)
                    .overlay(shape.strokeBorder(ThingsColor.separator, lineWidth: 0.5))
            case .etiket:
                // Een kaart met een dunne rand en links een streep in de kleur van de agenda.
                Rectangle().fill(ThingsColor.cardBackground)
                    .overlay(Rectangle().strokeBorder(ThingsColor.separator, lineWidth: 1))
                    .overlay(alignment: .leading) { Rectangle().fill(event.color).frame(width: 2) }
            case .diskette:
                // Papier op het stofblauw, met een streep links en een dunne rand in de kleur van de agenda (een
                // tint zou op het blauw vertroebelen).
                shape.fill(ThingsColor.cardBackground)
                    .overlay(alignment: .leading) { Rectangle().fill(event.color).frame(width: 3) }
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(event.color.opacity(0.6), lineWidth: 1))
            case .puls:
                // Een tint van de agenda met een lichtrandje bovenaan; wat nu bezig is vol, van licht naar vol.
                if pulsNow {
                    shape.fill(LinearGradient(colors: [event.color.opacity(0.78), event.color], startPoint: .top, endPoint: .bottom))
                } else {
                    shape.fill(event.color.opacity(dark ? 0.22 : 0.16))
                        .overlay(alignment: .top) {
                            Rectangle().fill(event.color.opacity(dark ? 0.35 : 0.22)).frame(height: 1)
                        }
                }
            }
        }
        .background(isLifted ? ThingsColor.backgroundContent : Color.clear)
        .clipShape(shape)
        // Schaduwen en de systeemtooltip alleen waar ze er zijn: ook een doorzichtige schaduw of een lege tooltip kost
        // per afspraak bij elk beeld (vergroten, zoomen, wisselen van week).
        .modifier(BlockShadow(color: glasCard ? .black.opacity(dark ? 0.3 : 0.07) : nil, radius: 3, y: 1.5))
        .modifier(BlockShadow(color: pulsNow ? event.color.opacity(dark ? 0.5 : 0.35) : nil, radius: 13, y: 6))
        .opacity(pulsPast ? (dark ? 0.5 : 0.6) : 1)
        .contentShape(Rectangle())
        // Glas en Etiket hebben het afspraakkaartje bij hover; daar geen systeemtooltip.
        .modifier(BlockHelp(text: look == .glas || look == .etiket ? nil
                            : "\(event.title)\n\(DutchDate.range(event.start, event.end))"))
        .accessibilityLabel("\(event.title), \(DutchDate.range(event.start, event.end))")
        .accessibilityHint("Opent de details van de afspraak")
    }
}

// MARK: - Concept-afspraak (stap 2)

private struct DraftBlock: View {
    let draft: ScheduleDraft
    let hourHeight: CGFloat
    let dayEnd: Date
    let reportsFrame: Bool

    @Environment(DragCoordinator.self) private var drag
    @State private var gripBase: Date?

    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(ThingsColor.accent.opacity(0.14))
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(ThingsColor.accent, lineWidth: 2)

            VStack(alignment: .leading, spacing: 1) {
                Text(Klantversie.aan ? draft.todoTitle : "GH: \(draft.todoTitle)")
                    .thingsFont(.tag)
                    .foregroundStyle(ThingsColor.textPrimary)
                    .lineLimit(2)
                Text(DutchDate.range(draft.start, draft.end))
                    .font(.werk(size: 10))
                    .foregroundStyle(ThingsColor.textSecondary)
                    .monospacedDigit()
            }
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            // Sleepgreep voor de eindtijd (stappen van 15 minuten).
            Capsule()
                .fill(ThingsColor.accent)
                .frame(width: 30, height: 5)
                .padding(.bottom, 3)
                .frame(maxWidth: .infinity)
                .frame(height: 16)
                .contentShape(Rectangle())
                .gesture(gripGesture)
                .onHover { inside in
                    if inside { NSCursor.resizeUpDown.set() } else { NSCursor.arrow.set() }
                }
                .accessibilityLabel("Eindtijd aanpassen")
        }
        .reportFrame(in: .named("agenda")) { frame in
            if reportsFrame { drag.draftFrame = frame }
        }
        .overlay(alignment: .bottomLeading) {
            if draft.step == .end {
                HStack(spacing: 6) {
                    Text("Eind \(DutchDate.time(draft.end))")
                        .thingsFont(.tag)
                        .foregroundStyle(ThingsColor.textPrimary)
                        .monospacedDigit()
                    Button("Volgende") { drag.draft?.step = .confirm }
                        .werkProminent()
                        .controlSize(.small)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule().fill(ThingsColor.backgroundContent)
                        .shadow(color: ThingsColor.cardShadow, radius: 4, y: 1)
                )
                .fixedSize()
                .offset(y: 34)
            }
        }
        .zIndex(2)
    }

    private var gripGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .main)
            .onChanged { value in
                if gripBase == nil {
                    gripBase = draft.end
                    drag.draft?.step = .end
                }
                guard let base = gripBase else { return }
                let baseMinutes = Int(base.timeIntervalSince(draft.start) / 60)
                let deltaMinutes = Int((value.translation.height / hourHeight * 60).rounded())
                drag.draft?.end = Scheduling.clampEnd(start: draft.start,
                                                      proposedMinutesAfterStart: baseMinutes + deltaMinutes,
                                                      dayEnd: dayEnd)
            }
            .onEnded { _ in
                gripBase = nil
                drag.draft?.step = .confirm
            }
    }
}

/// Opvangen van een mail boven een dagkolom, met de hoogte van de muis voor het stippelblok.
private struct MailDropDelegate: DropDelegate {
    @Binding var hoverY: CGFloat?
    let perform: (CGFloat, [NSItemProvider]) -> Bool

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.gmailMessage]) }
    func dropEntered(info: DropInfo) { hoverY = info.location.y }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        hoverY = info.location.y
        return DropProposal(operation: .copy)
    }
    func dropExited(info: DropInfo) { hoverY = nil }
    func performDrop(info: DropInfo) -> Bool {
        hoverY = nil
        return perform(info.location.y, info.itemProviders(for: [.gmailMessage]))
    }
}

// MARK: - Puls

/// Puls: het licht staat waar het nu is, midden in de kolom van vandaag op de lijn van nu, en valt zacht op de dagen
/// ernaast. Schuift mee met de tijd.
private struct PulsAgendaGlow: View {
    let days: [Date]
    let startHour: Int
    let hourHeight: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            GeometryReader { geo in
                let calendar = Calendar.current
                if let index = days.firstIndex(where: { calendar.isDateInToday($0) }) {
                    let columnWidth = geo.size.width / CGFloat(max(1, days.count))
                    let hours = timeline.date.timeIntervalSince(calendar.startOfDay(for: timeline.date)) / 3600 - Double(startHour)
                    PulsGlow(hue: Puls.cyaan, width: 470, height: 320, light: 0.2, dark: 0.2)
                        .position(x: columnWidth * (CGFloat(index) + 0.5), y: CGFloat(hours) * hourHeight)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Lichte slagschaduw achter de afspraakeditor, links en rechts even sterk (in elk thema).
private struct EditorDropShadow: ViewModifier {
    func body(content: Content) -> some View {
        content.shadow(color: .black.opacity(0.16), radius: 14, x: 0, y: 0)
    }
}

/// Een horizontale ScrollView die rechts verloopt naar wat doorzichtiger zolang er naar rechts nog meer staat.
private struct MoreToTheRight: ViewModifier {
    @State private var more = false

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentSize.width - geometry.containerSize.width - geometry.contentOffset.x > 1
                } action: { _, value in more = value }
                .mask {
                    HStack(spacing: 0) {
                        Rectangle()
                        if more {
                            LinearGradient(colors: [.black, .black.opacity(0.25)], startPoint: .leading, endPoint: .trailing)
                                .frame(width: 56)
                        }
                    }
                }
        } else {
            content
        }
    }
}

// MARK: - Kaartje bij hover

extension View {
    /// Glas en Etiket: een halve seconde stil op een afspraak toont een kaartje met de details ernaast.
    func eventHoverCard(_ event: AgendaEvent, enabled: Bool) -> some View {
        modifier(EventHoverCard(event: event, enabled: enabled))
    }
}

/// Welke afspraak het kaartje toont en waar die staat (in de agenda).
@MainActor @Observable
final class EventHoverState {
    static let shared = EventHoverState()
    static let space = "agendaHover"
    var event: AgendaEvent?
    var frame: CGRect = .zero
}

private struct EventHoverCard: ViewModifier {
    let event: AgendaEvent
    let enabled: Bool
    @State private var hovering = false
    /// De plek van de afspraak, buiten SwiftUI om bijgehouden: als `@State` tekende elke afspraak bij elk beeld van
    /// scrollen, vergroten of wisselen zichzelf opnieuw. Alleen het kaartje (bij hover) leest hem.
    @State private var place = Place()

    private final class Place { var frame: CGRect = .zero }

    private var active: Bool {
        let look = ThemeStore.shared.look
        return enabled && (look == .glas || look == .etiket)
    }

    func body(content: Content) -> some View {
        content
            // Alleen meten zolang de muis erop staat (het kaartje komt pas na een halve seconde).
            .background {
                if hovering {
                    Color.clear.onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(EventHoverState.space)) }) {
                        place.frame = $0
                    }
                }
            }
            .onHover { inside in
                hovering = inside
                if !inside { hide() }
            }
            .task(id: hovering) {
                guard hovering, active else { return }
                // Past er alleen de titel op (korter dan een uur): snel. Staat alles er al: pas na twee seconden.
                let onlyTitle = event.end.timeIntervalSince(event.start) < 3600
                try? await Task.sleep(for: .milliseconds(onlyTitle ? 500 : 2000))
                if !Task.isCancelled, hovering, active { show() }
            }
            .onChange(of: enabled) { _, on in if !on { hide() } }
            .onDisappear { hide() }
            // Testmodus: `-agendaHover "<titel>"` toont het kaartje meteen (om te bekijken zonder muis).
            .task {
                guard TestMode.isOn, UserDefaults.standard.string(forKey: "agendaHover") == event.title else { return }
                try? await Task.sleep(for: .seconds(2))
                if active { show() }
            }
    }

    private func show() {
        EventHoverState.shared.frame = place.frame
        EventHoverState.shared.event = event
    }

    private func hide() {
        if EventHoverState.shared.event?.id == event.id { EventHoverState.shared.event = nil }
    }
}

/// Het kaartje naast de afspraak: rechts ervan, of links als het daar niet past; nooit buiten de agenda.
private struct EventHoverOverlay: View {
    private let state = EventHoverState.shared
    @State private var cardSize: CGSize = CGSize(width: 270, height: 180)

    var body: some View {
        GeometryReader { geo in
            if let event = state.event {
                let f = state.frame
                let gap: CGFloat = 10
                let right = f.maxX + gap + cardSize.width <= geo.size.width - 8
                let x = right ? f.maxX + gap : max(8, f.minX - gap - cardSize.width)
                let y = min(max(8, f.minY), max(8, geo.size.height - cardSize.height - 8))
                EventHoverCardContent(event: event)
                    .onGeometryChange(for: CGSize.self, of: { $0.size }) { cardSize = $0 }
                    .offset(x: x, y: y)
                    .transition(.scale(scale: 0.96, anchor: right ? .leading : .trailing).combined(with: .opacity))
                    .id(event.id)
            }
        }
        .animation(.easeOut(duration: 0.12), value: state.event?.id)
        .allowsHitTesting(false)
    }
}

private struct EventHoverCardContent: View {
    let event: AgendaEvent

    var body: some View {
        let etiket = ThemeStore.shared.look == .etiket
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(event.title)
                    .font(.werk(size: 15, weight: .semibold))
                    .foregroundStyle(ThingsColor.textPrimary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Circle().fill(event.color).frame(width: 7, height: 7)
                    Text(event.calendarTitle)
                        .font(.werk(size: 12))
                        .foregroundStyle(ThingsColor.textSecondary)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                pill("calendar", event.start.formatted(.dateTime.weekday(.wide).day().month(.wide)
                    .locale(Locale(identifier: "nl_NL"))), etiket: etiket)
                if !event.isAllDay { pill("clock", DutchDate.range(event.start, event.end), etiket: etiket) }
                if let place = event.location?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty {
                    pill("mappin", place, etiket: etiket)
                }
                if !event.attendees.isEmpty {
                    pill("person.2", event.attendees.count == 1 ? event.attendees[0] : "\(event.attendees.count) personen",
                         etiket: etiket)
                }
            }
        }
        .padding(16)
        .frame(width: 270, alignment: .leading)
        .background {
            let shape = etiket ? AnyShape(Rectangle()) : AnyShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            shape.fill(ThingsColor.cardBackground)
                .overlay(shape.stroke(etiket ? ThingsColor.textTertiary : ThingsColor.separator, lineWidth: 1))
                .shadow(color: .black.opacity(etiket ? 0 : 0.14), radius: 18, y: 8)
        }
    }

    private func pill(_ icon: String, _ text: String, etiket: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.werk(size: 11, weight: .medium))
                .foregroundStyle(ThingsColor.textSecondary)
                .frame(width: 14)
            Text(text)
                .font(.werk(size: 12))
                .foregroundStyle(ThingsColor.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
        .background {
            if etiket {
                Rectangle().fill(ThingsColor.textPrimary.opacity(0.06))
            } else {
                Capsule().fill(ThingsColor.textPrimary.opacity(0.06))
            }
        }
    }
}

// MARK: - Glas: wieltjes en tijdlijn

/// Wat er in de tegel naast een wieltje staat: waar je landt als je loslaat.
struct WheelPreview {
    var main: String
    var step: String? = nil
    var detail: String = ""
}

/// Twee wieltjes in de kop: liggend door de dagen, staand zoomen in de tijd. Slepen, scrollen of de pijltjes zetten
/// stappen klaar; een tegel ernaast laat zien waar je landt, en pas bij loslaten (of een halve seconde stil) springt de
/// agenda erheen. Klikken op de ribbels zet terug (deze week; de werkdag van 7 tot 17).
private struct AgendaWheels: View {
    let onDays: (Int) -> Void
    let dayPreview: (Int) -> WheelPreview
    let onToday: () -> Void
    let onZoom: (Int) -> Void
    let zoomPreview: (Int) -> WheelPreview
    let zoomLimit: (Int) -> Int
    let onFit: () -> Void
    @Binding var previewing: Bool

    var body: some View {
        HStack(spacing: 14) {
            AgendaWheel(label: "Door de dagen", back: "Dag terug", forward: "Dag verder", center: "Deze week",
                        preview: dayPreview, previewing: $previewing, onCenter: onToday, onStep: onDays)
            AgendaWheel(label: "Inzoomen in tijd", back: "Uitzoomen", forward: "Inzoomen", center: "Werkdag 7–17",
                        vertical: true, preview: zoomPreview, limit: zoomLimit, previewing: $previewing,
                        onCenter: onFit, onStep: onZoom)
        }
    }
}

/// Vijf ribbels als een duimwieltje met een pijltje aan elk eind; de ribbels lopen mee met het slepen, in het accent
/// zolang de muis erop staat of er een stap klaarstaat. Staand: de ribbels liggen en de pijltjes wijzen omhoog en omlaag.
private struct AgendaWheel: View {
    let label: String
    let back: String
    let forward: String
    let center: String
    var vertical = false
    let preview: (Int) -> WheelPreview
    var limit: (Int) -> Int = { $0 }
    @Binding var previewing: Bool
    let onCenter: () -> Void
    /// Bij loslaten: het aantal stappen dat klaarstond.
    let onStep: (Int) -> Void
    @State private var hover = false
    @State private var dragged: CGFloat = 0
    @State private var phase: CGFloat = 0
    @State private var scrolled: CGFloat = 0
    /// Klaargezette stappen; de tegel laat zien waar die landen.
    @State private var pending = 0
    @State private var landing: Task<Void, Never>?
    /// Trackpad en Magic Mouse: zoveel punten per stap (een muiswiel: één tik is één stap).
    private static let stepWidth: CGFloat = 28
    private static let opacities: [Double] = [0.2, 0.42, 0.75, 0.42, 0.2]
    /// Staand kort en dicht (in de kop naast Vandaag), liggend ruimer.
    private var spacing: CGFloat { vertical ? 2.5 : 5.5 }
    /// Afstand van ribbel tot ribbel: het draaien loopt rond per ribbel.
    private var pitch: CGFloat { 1.5 + spacing }

    var body: some View {
        let stack = vertical ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: 1))
        stack {
            WheelArrow(systemImage: vertical ? "chevron.up" : "chevron.left", vertical: vertical, wheelHover: hover,
                       label: back) { step(-1) }
            ribs
            WheelArrow(systemImage: vertical ? "chevron.down" : "chevron.right", vertical: vertical, wheelHover: hover,
                       label: forward) { step(1) }
        }
        .background(ScrollCatcher(onScroll: scrolledBy))
        // Dagen: vooruit rechts, terug links. Zoomen: rechts ernaast, inzoomen loopt omlaag, uitzoomen omhoog (boven
        // het wieltje is in de kop geen plek). Een punt op die rand of hoek, met de tegel eraan.
        .overlay(alignment: vertical ? (pending > 0 ? .topTrailing : .bottomTrailing)
                                     : (pending > 0 ? .trailing : .leading)) {
            Color.clear.frame(width: 0, height: 0)
                .overlay(alignment: vertical ? (pending > 0 ? .topLeading : .bottomLeading)
                                             : (pending > 0 ? .leading : .trailing)) { tile }
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: pending == 0)
        .zIndex(pending != 0 ? 1 : 0)
        .onHover { inside in
            hover = inside
            if !inside { scrolled = 0; withAnimation(.easeOut(duration: 0.2)) { phase = 0 } }
        }
        .animation(.easeOut(duration: 0.12), value: hover)
        .onDisappear { landing?.cancel() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    @ViewBuilder private var tile: some View {
        if pending != 0 {
            WheelTile(preview: preview(pending))
                .fixedSize()
                .padding(pending > 0 || vertical ? .leading : .trailing, 10)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
        }
    }

    private var ribs: some View {
        let stack = vertical ? AnyLayout(VStackLayout(spacing: spacing)) : AnyLayout(HStackLayout(spacing: spacing))
        return stack {
            ForEach(0..<5, id: \.self) { i in
                Capsule()
                    .frame(width: vertical ? 12 : 1.5, height: vertical ? 1.5 : 12)
                    .opacity(Self.opacities[i])
            }
        }
        .offset(x: vertical ? 0 : phase, y: vertical ? phase : 0)
        .frame(width: vertical ? 18 : 38, height: vertical ? 18 : 18)
        .clipped()
        .foregroundStyle(hover || pending != 0 ? ThingsColor.running : ThingsColor.textTertiary)
        .contentShape(Rectangle())
        .onTapGesture {
            discard()
            onCenter()
        }
        .gesture(DragGesture(minimumDistance: 2)
            .onChanged { value in
                let moved = vertical ? value.translation.height : value.translation.width
                phase = (moved - dragged).truncatingRemainder(dividingBy: pitch)
                if abs(moved - dragged) >= Self.stepWidth {
                    let steps = Int((moved - dragged) / Self.stepWidth)
                    dragged += CGFloat(steps) * Self.stepWidth
                    add(steps)
                }
            }
            .onEnded { _ in
                dragged = 0
                withAnimation(.easeOut(duration: 0.2)) { phase = 0 }
                land()
            })
        .help(label)
        .accessibilityLabel(center)
        .accessibilityAddTraits(.isButton)
        .accessibilityAdjustableAction { direction in
            onStep(direction == .increment ? 1 : -1)
        }
    }

    /// Eén of meer stappen klaarzetten en landen na een halve seconde zonder nieuwe stap.
    private func step(_ steps: Int) {
        add(steps)
        arm()
    }

    private func add(_ steps: Int) {
        pending = limit(pending + steps)
        previewing = pending != 0
    }

    private func arm() {
        landing?.cancel()
        landing = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            land()
        }
    }

    /// Loslaten: de agenda springt naar wat in de tegel stond.
    private func land() {
        landing?.cancel()
        let steps = pending
        pending = 0
        previewing = false
        if steps != 0 { onStep(steps) }
    }

    private func discard() {
        landing?.cancel()
        pending = 0
        previewing = false
    }

    /// Het scrollwiel (horizontaal en verticaal) draait het wieltje; alleen boven het wieltje (`ScrollCatcher` kijkt
    /// naar de plek van de muis), dus een gemist verlaten van de muis houdt het scrollen in de rest niet tegen.
    /// Trackpad en Magic Mouse landen bij loslaten (het uitlopen van een veeg telt niet mee); zonder vingerfase (een
    /// muiswiel) na een halve seconde stil.
    private func scrolledBy(_ event: NSEvent) {
        guard event.momentumPhase.isEmpty else { return }
        // Naar hoe het wieltje of de vingers echt bewegen, met of zonder "natuurlijk scrollen": omlaag is verder
        // (inzoomen, latere dagen), omhoog terug (uitzoomen); naar links vegen is verder, zoals bladeren.
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        let raw = sign * (event.scrollingDeltaY - event.scrollingDeltaX)
        // Een muiswiel: één tik is één stap, hoe hard je ook draait (macOS versnelt de regels per tik).
        guard event.hasPreciseScrollingDeltas else {
            guard raw != 0 else { return }
            phase = (phase + (raw > 0 ? pitch : -pitch) / 2).truncatingRemainder(dividingBy: pitch)
            step(raw > 0 ? 1 : -1)
            return
        }
        phase = (phase + raw / 3).truncatingRemainder(dividingBy: pitch)
        scrolled += raw
        if abs(scrolled) >= Self.stepWidth {
            let steps = Int(scrolled / Self.stepWidth)
            scrolled -= CGFloat(steps) * Self.stepWidth
            add(steps)
        }
        if event.phase == .ended || event.phase == .cancelled {
            scrolled = 0
            withAnimation(.easeOut(duration: 0.2)) { phase = 0 }
            land()
        } else if event.phase.isEmpty {
            arm()   // geen vingerfase: landen na een halve seconde stil
        } else {
            landing?.cancel()   // vingers liggen nog: wachten op loslaten
        }
    }
}

/// De tegel naast een wieltje: waar je landt (week, dagen of de uren in beeld) en hoeveel stappen dat is.
private struct WheelTile: View {
    let preview: WheelPreview

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(preview.main)
                    .font(.werk(size: 15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(ThingsColor.textPrimary)
                if let step = preview.step {
                    Text(step)
                        .font(.werk(size: 11.5, weight: .semibold))
                        .foregroundStyle(ThingsColor.running)
                }
            }
            if !preview.detail.isEmpty {
                Text(preview.detail)
                    .font(.werk(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(ThingsColor.textSecondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 7)
        .padding(.bottom, 8)
        .background(GlasSheen(shape: RoundedRectangle(cornerRadius: 16, style: .continuous)))
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}

/// Een klein pijltje aan het eind van een wieltje: één stap; licht op als de muis erop staat.
private struct WheelArrow: View {
    let systemImage: String
    let vertical: Bool
    let wheelHover: Bool
    let label: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.werk(size: 8, weight: .bold))
                .frame(width: vertical ? 18 : 10, height: vertical ? 7 : 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(hover || wheelHover ? ThingsColor.running : ThingsColor.textTertiary)
        .opacity(hover ? 1 : wheelHover ? 0.55 : 0.4)
        .scaleEffect(hover ? 1.2 : 1)
        .animation(.easeOut(duration: 0.12), value: hover)
        .onHover { hover = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Glas: de kleuren die op de site achter de glaskaart langs drijven; elke agenda krijgt de dichtstbijzijnde tint.
enum GlasEventPalette {
    private static let colors: [(hue: Double, color: Color)] = [
        (211, Color(red: 10 / 255, green: 132 / 255, blue: 1)),        // blauw
        (15, Color(red: 1, green: 107 / 255, blue: 61 / 255)),         // oranje
        (135, Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)), // groen
        (348, Color(red: 1, green: 55 / 255, blue: 95 / 255)),         // roze
        (50, Color(red: 1, green: 214 / 255, blue: 10 / 255)),         // geel
        (280, Color(red: 191 / 255, green: 90 / 255, blue: 242 / 255)), // paars
    ]

    static func color(for calendar: Color) -> Color {
        guard let rgb = NSColor(calendar).usingColorSpace(.sRGB), rgb.saturationComponent > 0.15 else {
            return colors[0].color
        }
        let hue = rgb.hueComponent * 360
        return colors.min { distance($0.hue, hue) < distance($1.hue, hue) }!.color
    }

    /// De letters op een lichte tint van `color`: licht een donkere tint ervan, donker een lichte.
    static func ink(_ color: Color, dark: Bool) -> Color {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return ThingsColor.textPrimary }
        let (to, t): (CGFloat, CGFloat) = dark ? (1, 0.45) : (0, 0.58)
        return Color(red: c.redComponent + (to - c.redComponent) * t,
                     green: c.greenComponent + (to - c.greenComponent) * t,
                     blue: c.blueComponent + (to - c.blueComponent) * t)
    }

    private static func distance(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b).truncatingRemainder(dividingBy: 360)
        return min(d, 360 - d)
    }
}

/// 60 dagen vanaf vandaag: hoe drukker, hoe hoger het oranje streepje; weekend een grijze stip, vandaag een ring.
/// Onder de muis groeit de rij als het Dock en staat de datum erboven; klikken gaat naar die week.
private struct AgendaTimeline: View {
    let hiddenIDs: Set<String>
    let shown: [Date]
    let onPick: (Date) -> Void
    @State private var hover: Int?
    /// Voorkeuren › Agenda › Tijdlijn: agenda's die niet meetellen voor druk of rustig.
    @AppStorage(SettingsKey.timelineIgnored) private var ignoredRaw = ""
    private let service = CalendarService.shared
    private let calendar = Calendar.current

    var body: some View {
        let today = calendar.startOfDay(for: .now)
        let days = (0..<60).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let counts = Self.counts(days, service: service, hidden: hiddenIDs.union(AppSettings.parseHidden(ignoredRaw)))
        let visible = Set(shown.map { calendar.startOfDay(for: $0) })
        return HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.offset) { i, day in
                mark(day: day, count: counts[i], index: i, inView: visible.contains(day))
                    .scaleEffect(magnify(i), anchor: .bottom)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .contentShape(Rectangle())
                    .onHover { hover = $0 ? i : (hover == i ? nil : hover) }
                    .onTapGesture { onPick(day) }
                    .overlay(alignment: .top) {
                        if hover == i {
                            Text(day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)
                                .locale(Locale(identifier: "nl_NL"))))
                                .font(.werk(size: 11, weight: .semibold))
                                .foregroundStyle(ThingsColor.textPrimary)
                                .fixedSize()
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(ThingsColor.cardBackground)
                                    .shadow(color: .black.opacity(0.12), radius: 6, y: 4))
                                .overlay(Capsule().strokeBorder(ThingsColor.separator, lineWidth: 0.5))
                                .offset(y: -30)
                                .transition(.opacity.combined(with: .offset(y: 4)))
                                .zIndex(1)
                        }
                    }
                    .zIndex(hover == i ? 1 : 0)
                    .accessibilityElement()
                    .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).day().month(.wide)
                        .locale(Locale(identifier: "nl_NL"))) + ", \(counts[i]) afspraken")
                    .accessibilityAddTraits(.isButton)
            }
        }
        .frame(height: 15)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: hover)
    }

    @ViewBuilder private func mark(day: Date, count: Int, index: Int, inView: Bool) -> some View {
        let lit = hover == index || inView
        // Werkdagen oranje (wat in beeld is voller), het weekend een grijs bolletje.
        let color = ThingsColor.running.opacity(lit ? 1 : 0.6)
        // Half zo hoog als eerst: een dunne tijdlijn onderin (een volle dag 13 pt).
        if index == 0 {
            Circle().strokeBorder(ThingsColor.running, lineWidth: 1.5).frame(width: 6, height: 6)
        } else if calendar.isDateInWeekend(day) {
            Circle().fill(ThingsColor.textTertiary.opacity(0.3)).frame(width: 2.5, height: 2.5)
        } else if count == 0 {
            // Een lege werkdag: een leeg rondje; één afspraak is een puntje.
            Circle().strokeBorder(color, lineWidth: 1).frame(width: 4.5, height: 4.5)
        } else if count == 1 {
            Circle().fill(color).frame(width: 3, height: 3)
        } else {
            Capsule().fill(color).frame(width: 2.5, height: min(13, 4 + CGFloat(count - 2) * 1.8))
        }
    }

    /// Aantal afspraken met tijd per dag (volgt `revision`, dus live mee met de agenda).
    private static func counts(_ days: [Date], service: CalendarService, hidden: Set<String>) -> [Int] {
        _ = service.revision
        guard let first = days.first, let last = days.last,
              let end = Calendar.current.date(byAdding: .day, value: 1, to: last) else { return [] }
        // Eén datumberekening per afspraak, niet 60: dit loopt bij elke weekwissel en elke hover (het haperde mee).
        var counts = Array(repeating: 0, count: days.count)
        for event in service.events(from: first, to: end, hiddenCalendarIDs: hidden) where !event.isAllDay {
            if let i = Calendar.current.dateComponents([.day], from: first, to: Calendar.current.startOfDay(for: event.start)).day,
               counts.indices.contains(i) { counts[i] += 1 }
        }
        return counts
    }

    /// Als het Dock: groot onder de muis, aflopend over drie buren.
    private func magnify(_ i: Int) -> CGFloat {
        guard let hover else { return 1 }
        let d = abs(i - hover)
        return d < 4 ? [1.8, 1.5, 1.25, 1.1][d] : 1
    }
}

/// ⌘← en ⌘→: een week terug of verder zolang `active` waar is, behalve terwijl je in een tekstveld typt.
// shortcut: de grote weergave telt in elk venster; per venster scheiden als er twee hoofdvensters open staan.
struct WeekArrowKeys: ViewModifier {
    let active: () -> Bool
    let step: (Int) -> Void
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard monitor == nil else { return }
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                        .subtracting([.function, .numericPad])
                    guard flags == .command, event.keyCode == 123 || event.keyCode == 124,
                          !(NSApp.keyWindow?.firstResponder is NSText), active() else { return event }
                    step(event.keyCode == 123 ? -1 : 1)
                    return nil
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }
}
