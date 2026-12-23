import SwiftUI
import WerkbankCore

/// De weergaven van de agenda: dag, drie werkdagen, werkweek en de lijst met wat er de komende twee weken staat.
enum AgendaMode: String, Hashable {
    case dag, drie, week, lijst
}

/// Datums voor de agenda: weken beginnen op maandag (ISO), Nederlandse namen.
enum AgendaDates {
    static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "nl_NL")
        cal.timeZone = .current
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        return cal
    }()

    /// Het grid van de dag- en weekweergave: de hele dag. Eerder 07:00–19:00, maar een afspraak buiten die uren werd
    /// dan tegen de rand geplakt en lag over een andere heen (bv. 06:00–07:00 over 07:00–08:00).
    static let startHour = 0
    static let endHour = 24
    /// Waar het grid bij openen naartoe scrolt als er niets eerder staat.
    static let dayStartHour = 7
    static let hourHeight: CGFloat = 52

    private static func formatter(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "nl_NL")
        f.dateFormat = pattern
        return f
    }

    private static let weekdayLong = formatter("EEEE")
    private static let monthLong = formatter("LLLL")
    private static let dayMonth = formatter("d MMMM")

    static func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    static func adding(days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }

    static func monday(of date: Date) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? startOfDay(date)
    }

    /// Maandag tot en met vrijdag van de week van `date`.
    static func workdays(of date: Date) -> [Date] {
        let first = Self.monday(of: date)
        return (0..<5).map { adding(days: $0, to: first) }
    }

    static func isToday(_ date: Date) -> Bool { calendar.isDateInToday(date) }

    static func isWeekend(_ date: Date) -> Bool { calendar.isDateInWeekend(date) }

    static func sameDay(_ a: Date, _ b: Date) -> Bool { calendar.isDate(a, inSameDayAs: b) }

    /// Volgende of vorige werkdag (weekend overgeslagen).
    static func workday(after date: Date, by step: Int) -> Date {
        var day = adding(days: step, to: startOfDay(date))
        while isWeekend(day) { day = adding(days: step, to: day) }
        return day
    }

    static func firstOfMonth(_ date: Date) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? startOfDay(date)
    }

    static func addingMonths(_ months: Int, to date: Date) -> Date {
        calendar.date(byAdding: .month, value: months, to: date) ?? date
    }

    static func week(_ date: Date) -> Int { DutchDate.isoWeek(date) }

    /// "DO"
    static func weekdayShort(_ date: Date) -> String { DutchDate.weekdayShort(date).phCaps }

    /// "DONDERDAG 26"
    static func dayTitle(_ date: Date) -> String {
        "\(weekdayLong.string(from: date)) \(calendar.component(.day, from: date))".phCaps
    }

    /// "NOVEMBER"
    static func monthName(_ date: Date) -> String { monthLong.string(from: date).phCaps }

    /// "DONDERDAG 26 NOVEMBER"
    static func dayAndMonth(_ date: Date) -> String {
        "\(weekdayLong.string(from: date)) \(dayMonth.string(from: date))".phCaps
    }

    /// "23 – 27 NOVEMBER", of "30 NOVEMBER – 4 DECEMBER".
    /// `count` werkdagen vanaf `date` (of de eerstvolgende werkdag), weekenden overgeslagen.
    static func workdays(from date: Date, count: Int) -> [Date] {
        var day = startOfDay(date)
        while isWeekend(day) { day = adding(days: 1, to: day) }
        var days = [day]
        while days.count < count { days.append(workday(after: days[days.count - 1], by: 1)) }
        return days
    }

    static func workweekRange(_ date: Date) -> String { range(workdays(of: date)) }

    /// "1 – 3 DECEMBER", of "28 NOVEMBER – 2 DECEMBER" over een maandgrens.
    static func range(_ days: [Date]) -> String {
        guard let first = days.first, let last = days.last else { return "" }
        let firstDay = calendar.component(.day, from: first)
        if calendar.component(.month, from: first) == calendar.component(.month, from: last) {
            return "\(firstDay) – \(dayMonth.string(from: last))".phCaps
        }
        return "\(dayMonth.string(from: first)) – \(dayMonth.string(from: last))".phCaps
    }

    static func dayNumber(_ date: Date) -> Int { calendar.component(.day, from: date) }

    /// Positie in het grid (00:00 = 0), begrensd op het grid. `hourHeight`: liggend is een uur lager.
    static func offset(of date: Date, on day: Date, hourHeight: CGFloat = hourHeight) -> CGFloat {
        let hours = date.timeIntervalSince(startOfDay(day)) / 3600
        let clamped = min(max(hours, Double(startHour)), Double(endHour))
        return CGFloat(clamped - Double(startHour)) * hourHeight
    }

    static var gridHeight: CGFloat { gridHeight(hourHeight) }

    static func gridHeight(_ hourHeight: CGFloat) -> CGFloat { CGFloat(endHour - startHour) * hourHeight }

    /// Maandag tot en met zondag van de week van `date`.
    static func weekDays(of date: Date) -> [Date] {
        let first = monday(of: date)
        return (0..<7).map { adding(days: $0, to: first) }
    }

    /// 3 dagen: vanaf een werkdag drie werkdagen; vanaf zaterdag of zondag zaterdag, zondag en maandag.
    static func threeDays(from date: Date) -> [Date] {
        let day = startOfDay(date)
        if isWeekend(day) {
            let saturday = calendar.component(.weekday, from: day) == 7 ? day : adding(days: -1, to: day)
            return (0..<3).map { adding(days: $0, to: saturday) }
        }
        return workdays(from: day, count: 3)
    }

    /// "26 NOV"
    static func dayMonthShort(_ date: Date) -> String {
        "\(dayNumber(date)) \(shortMonth.string(from: date).replacingOccurrences(of: ".", with: ""))".phCaps
    }

    /// "23 – 27 NOV", of "30 NOV – 4 DEC".
    static func shortRange(_ days: [Date]) -> String {
        guard let first = days.first, let last = days.last else { return "" }
        if calendar.component(.month, from: first) == calendar.component(.month, from: last) {
            return "\(dayNumber(first)) – \(dayMonthShort(last))"
        }
        return "\(dayMonthShort(first)) – \(dayMonthShort(last))"
    }

    private static let shortMonth = formatter("MMM")

    /// Het uur om bij openen naartoe te scrollen: een uur voor nu (niet voor 07:00), maar nooit voorbij de eerste
    /// afspraak met een tijd, zodat een vroege afspraak in beeld is.
    /// Waar het uur bij openen komt te staan: 12 pt onder de bovenkant, zodat het uurlabel (dat iets boven zijn lijn
    /// staat) niet half onder de rand valt. Een anker op (0,5; a) legt dat punt van de rij op hetzelfde punt van het beeld.
    static func anchor(rowHeight: CGFloat, in viewHeight: CGFloat) -> UnitPoint {
        guard viewHeight > rowHeight + 12 else { return .top }
        return UnitPoint(x: 0.5, y: 12 / (viewHeight - rowHeight))
    }

    static func scrollHour(events: [AgendaEvent]) -> Int {
        let now = calendar.component(.hour, from: .now)
        var target = max(now - 1, dayStartHour)
        if let first = events.filter({ !$0.isAllDay }).map({ calendar.component(.hour, from: $0.start) }).min() {
            target = min(target, first)
        }
        return min(max(target, startHour), endHour - 1)
    }
}

extension AgendaEvent {

    func overlaps(day: Date) -> Bool {
        let start = AgendaDates.startOfDay(day)
        let end = AgendaDates.adding(days: 1, to: start)
        return self.start < end && self.end > start
    }
}

/// Een afspraak met zijn plek naast overlappende afspraken.
struct AgendaPlacedEvent: Identifiable {
    let event: AgendaEvent
    let lane: Int
    let lanes: Int
    /// Hoeveel banen breed (rechts erbij zolang daar niets staat).
    let span: Int

    var id: String { event.id }

    static func place(_ events: [AgendaEvent]) -> [AgendaPlacedEvent] {
        let slots = EventLayout.assign(events.map { (start: $0.start, end: $0.end) })
        return zip(events, slots).map { AgendaPlacedEvent(event: $0, lane: $1.lane, lanes: max(1, $1.laneCount),
                                                                  span: max(1, $1.span)) }
    }
}

// MARK: - Hele dagen

/// Compacte lijst bovenaan met afspraken van een hele dag: één regel van 22 pt per afspraak, in een putje met een
/// inktlijn eronder.
struct AgendaPersonalBand: View {
    let events: [AgendaEvent]
    let onOpen: (AgendaEvent) -> Void

    var body: some View {
        if !events.isEmpty {
            VStack(spacing: 0) {
                ForEach(events) { event in
                    // Een tik opent de afspraak; een veeg niet (dan gaat de agenda een dag verder).
                    Group {
                        HStack(spacing: 8) {
                            Text(AgendaDates.weekdayShort(event.start))
                                .font(Ph.text(9.5, .semibold))
                                .phTracking(0.8)
                                .foregroundStyle(Ph.ink2)
                                .phNameColumn()
                            Text(Ph.caps("HELE DAG"))
                                .font(Ph.text(11))
                                .foregroundStyle(Ph.ink2)
                            Text(event.title)
                                .font(Ph.text(11, .medium))
                                .foregroundStyle(event.end < .now ? Ph.ink3 : Ph.ink)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, Ph.isGlas ? 14 : 8)
                        .frame(height: 22)
                        .overlay(alignment: .bottom) {
                            // Glas: een lijn alleen tússen de regels.
                            PhRect().fill(Ph.line.opacity(Ph.isGlas && event.id == events.last?.id ? 0 : 1)).frame(height: 1)
                                .padding(.leading, Ph.isGlas ? 14 : 0)
                        }
                        .contentShape(PhRect())
                    }
                    .onTapGesture { onOpen(event) }
                    .accessibilityAddTraits(.isButton)
                }
            }
            .phNameScope()
            .phWell(Ph.band, radius: 14)
            .overlay(alignment: .bottom) { if !Ph.isGlas { PhRect().fill(Ph.rule).frame(height: 2) } }
            // Glas: aan drie kanten 14 van de rand van de kaart (die zelf links 6 en rechts 12 inspringt), zo loopt de
            // hoek mee met die van de kaart.
            .padding(.leading, Ph.isGlas ? 8 : 16)
            .padding(.trailing, Ph.isGlas ? 2 : 16)
            .padding(.top, Ph.isGlas ? 14 : 6)
            .padding(.bottom, Ph.isGlas ? 8 : 0)
        }
    }
}

// MARK: - Blok in het grid

/// Een afspraak als wit blok met inktrand en een gekleurde rand (links in de dag, boven in de week).
struct AgendaBlock: View {
    let event: AgendaEvent
    let height: CGFloat
    /// Weekweergave: heel kleine tekst, gekleurde rand boven.
    var small = false

    private var isPast: Bool { event.end <= .now }
    private var radius: CGFloat { Self.radius(height: height, small: small) }
    /// Glas: ruim rond op de dag, klein in de smalle weekkolommen; een lage afspraak wordt een capsule.
    static func radius(height: CGFloat, small: Bool) -> CGFloat { Ph.isGlas && !small ? min(12, height / 2) : 6 }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                // Glas: getint vlak met een kleurbalk, zoals Apple Agenda (en de Mac in Glas).
                if Ph.isGlas {
                    PhRect(radius: radius).fill(Ph.card)
                        .overlay(PhRect(radius: radius).fill(event.color.opacity(Ph.isDark ? 0.3 : 0.18)))
                } else {
                    PhRect().fill(Ph.card).shadow(color: Ph.shade.opacity(0.12), radius: 1, y: 1)
                }
            }
            .overlay(PhRect(radius: radius).strokeBorder(Ph.isGlas ? .clear : Ph.edge, lineWidth: 1))
            .overlay(alignment: small ? .top : .leading) {
                if small {
                    PhRect().fill(event.color).frame(height: 3)
                } else if Ph.isGlas {
                    // Een ronde kleurstaaf binnen de ronde hoek, geen rechte rand die eruit steekt.
                    Capsule().fill(event.color).frame(width: 4).padding(.vertical, 6).padding(.leading, 6)
                } else {
                    PhRect().fill(event.color).frame(width: 4)
                }
            }
            .clipShape(PhRect(radius: radius))
            .opacity(isPast ? 0.55 : 1)
            .contentShape(PhRect())
    }

    @ViewBuilder private var content: some View {
        if small {
            VStack(alignment: .leading, spacing: 0) {
                Text(DutchDate.time(event.start))
                    .font(Ph.text(8.5))
                    .monospacedDigit()
                    .foregroundStyle(Ph.ink2)
                    .lineLimit(1)
                // Glas: Geist is breder; kleiner en strakker, anders breken woorden in smalle kolommen af.
                Text(event.title)
                    .font(Ph.isGlas ? .geist(9.5, .semibold) : Ph.text(9.5, .semibold))
                    .tracking(Ph.isGlas ? -0.2 : 0)
                    .foregroundStyle(Ph.ink)
                    .lineLimit(max(1, Int((height - 14) / 11)))
            }
            .padding(.horizontal, 3)
            .padding(.top, 4)
            .padding(.bottom, 1)
        } else if height < 30 {
            HStack(spacing: 8) {
                Text(event.title)
                    .font(Ph.text(13, .semibold))
                    .foregroundStyle(Ph.ink)
                    .lineLimit(1)
                Text(meta)
                    .font(Ph.text(11.5))
                    .monospacedDigit()
                    .foregroundStyle(Ph.ink2)
                    .lineLimit(1)
            }
            .padding(.leading, Ph.isGlas ? 18 : 12)
            .padding(.trailing, 8)
            .frame(maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(Ph.text(13, .semibold))
                    .foregroundStyle(Ph.ink)
                    .lineLimit(height > 60 ? 2 : 1)
                Text(meta)
                    .font(Ph.text(11.5))
                    .monospacedDigit()
                    .foregroundStyle(Ph.ink2)
                    .lineLimit(1)
            }
            .padding(.leading, Ph.isGlas ? 18 : 12)
            .padding(.trailing, 8)
            .padding(.vertical, Ph.isGlas ? 6 : 4)
        }
    }

    private var meta: String {
        let time = "\(DutchDate.time(event.start)) – \(DutchDate.time(event.end))"
        if let location = event.location { return "\(time) · \(location)" }
        return time
    }
}

/// De tijd als pilletje bij de uren: nu, en het nieuwe begin van een afspraak die je verschuift.
struct AgendaTimeTag: View {
    let date: Date
    /// In de smalle urenkolom van de week: ":45", en op het hele uur het uur zelf.
    var short = false

    private var text: String {
        let time = DutchDate.time(date)
        guard short else { return time }
        return String(time.hasSuffix(":00") ? time.prefix(2) : time.suffix(3))
    }

    var body: some View {
        Text(text)
            .font(Ph.text(8.5, .bold))
            .monospacedDigit()
            .contentTransition(.identity)
            .foregroundStyle(Ph.isGlas ? .white : Ph.paper)
            .padding(.horizontal, Ph.isGlas ? 3 : 1)
            .padding(.vertical, 1)
            .background(PhRect(radius: 99).fill(Ph.isGlas ? Ph.lime : Ph.ink))
            .fixedSize()
    }
}

// MARK: - Een afspraak verschuiven

/// Een bestaande afspraak vasthouden en langs de uren schuiven, per kwartier (`EventDragMath`, zoals op de Mac).
/// Loslaten legt hem vast; een herhalende afspraak vraagt eerst of de volgende meegaan. Vasthouden zonder te schuiven
/// opent hem, zoals een tik.
@MainActor @Observable
final class AgendaShift {
    struct Move {
        let from: AgendaEvent
        /// Dezelfde afspraak op de tijd waar hij nu hangt.
        var to: AgendaEvent
    }

    private(set) var move: Move?
    /// Losgelaten en herhalend: de vraag staat open.
    private(set) var asks = false
    @ObservationIgnored private var grabbedAt: CGFloat = 0
    @ObservationIgnored private var slid = false

    /// `y`: de hoogte van je vinger in het blok zelf, dat tijdens het schuiven blijft staan.
    func press(_ event: AgendaEvent, _ state: UIGestureRecognizer.State, at y: CGFloat, hourHeight: CGFloat,
               onOpen: (AgendaEvent) -> Void) {
        if state == .began {
            guard CalendarService.shared.writableCalendars.contains(where: { $0.id == event.calendarID }) else { return }
            grabbedAt = y
            slid = false
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            withAnimation(PhMotion.press) { move = Move(from: event, to: event) }
            return
        }
        guard let move, move.from.id == event.id else {
            // Niet te wijzigen: loslaten is dan gewoon een tik.
            if state == .ended { onOpen(event) }
            return
        }
        switch state {
        case .changed:
            // Pas na een stukje: een trillende vinger verschuift niets.
            guard slid || abs(y - grabbedAt) > 6 else { return }
            slid = true
            let day = AgendaDates.startOfDay(event.start)
            let start = Int(event.start.timeIntervalSince(day) / 60)
            let new = EventDragMath.moved(start: start, end: Int(event.end.timeIntervalSince(day) / 60),
                                          delta: Int((y - grabbedAt) / hourHeight * 60),
                                          visible: AgendaDates.startHour * 60 ... AgendaDates.endHour * 60)
            let difference = TimeInterval(new.start - start) * 60
            let to = event.with(start: event.start + difference, end: event.end + difference)
            guard to.start != move.to.start else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.easeOut(duration: 0.1)) { self.move?.to = to }
        case .ended:
            if !slid {
                cancel()
                onOpen(event)
            } else if move.to.start == event.start {
                cancel()
            } else if event.isRecurring {
                asks = true
            } else {
                commit(move, thisAndFuture: false)
            }
        default:
            cancel()
        }
    }

    func commit(_ move: Move, thisAndFuture: Bool) {
        do {
            let undo = try CalendarService.shared.reschedule(move.from, start: move.to.start, end: move.to.end,
                                                             thisAndFuture: thisAndFuture)
            if let undo { PhoneUndo.shared.show("Verschoven", detail: move.from.title, icon: "clock", undo: undo) }
        } catch {
            AppState.shared.announce("Verschuiven mislukt: \(error.localizedDescription)", seconds: 6)
        }
        cancel()
    }

    /// Neerleggen: de schaduw gaat weg; wie nog niet vastligt, glijdt terug.
    func cancel() {
        asks = false
        withAnimation(PhMotion.close) { move = nil }
    }
}

/// Het uurgrid knipt alleen boven en onder af: opzij lopen de schaduw van een opgetilde afspraak en het tijdpilletje
/// door tot de rand van de kaart.
struct AgendaGridClip: ViewModifier {
    func body(content: Content) -> some View {
        content.scrollClipDisabled().padding(.horizontal, 12).clipped().padding(.horizontal, -12)
    }
}

/// Optillen en neerleggen: de schaduw komt op en gaat weg. Gaat de afspraak terug, dan glijdt hij naar waar hij stond.
/// (Een overgang ligt om het blok mét zijn verschuiving; een vlak hierin zou boven aan het raster komen.)
private struct AgendaLift: ViewModifier {
    let up: Bool
    var back: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .shadow(color: Ph.shade.opacity(up ? (Ph.isDark ? 0.6 : 0.25) : 0), radius: 10, y: 5)
            .offset(y: back)
    }
}

/// Op een blok in het uurgrid: vasthouden tilt de afspraak op. Het blok zelf blijft bleek staan; het opgetilde
/// (`lifted`) ligt erboven met een schaduw en, bij een herhaling, de vraag eraan.
struct AgendaShifting: ViewModifier {
    let shift: AgendaShift
    /// De afspraak zoals hij in de agenda staat.
    let origin: AgendaEvent
    /// Dezelfde, op de tijd waar dit blok hem laat zien.
    let event: AgendaEvent
    let hourHeight: CGFloat
    /// De hoeken van het blok.
    let radius: CGFloat
    let lifted: Bool
    let onOpen: (AgendaEvent) -> Void

    func body(content: Content) -> some View {
        if lifted {
            content
                // De tijd springt mee; anders vloeien de oude en de nieuwe bij elk kwartier door elkaar.
                .contentTransition(.identity)
                // Dekkend: een voorbije afspraak is half doorzichtig en liet de schaduw en het origineel doorschijnen.
                .background(PhRect(radius: radius).fill(Ph.card))
                // Eén laag, één schaduw.
                .compositingGroup()
                .allowsHitTesting(false)
                .confirmationDialog("Afspraak verschuiven?",
                                    isPresented: Binding(get: { shift.asks }, set: { if !$0 { shift.cancel() } }),
                                    titleVisibility: .visible, presenting: shift.move) { move in
                    Button("Alleen deze") { shift.commit(move, thisAndFuture: false) }
                    Button("Deze en alle volgende") { shift.commit(move, thisAndFuture: true) }
                    Button("Annuleer", role: .cancel) {}
                }
                .transition(.modifier(
                    active: AgendaLift(up: false, back: origin.start.timeIntervalSince(event.start) / 3600 * hourHeight),
                    identity: AgendaLift(up: true)))
                // Ook tijdens het terugglijden boven de andere afspraken.
                .zIndex(1)
        } else {
            content
                .opacity(shift.move?.from.id == event.id ? 0.3 : 1)
                .gesture(AgendaPressGesture(duration: 0.3) { state, location in
                    shift.press(event, state, at: location.y, hourHeight: hourHeight, onOpen: onOpen)
                })
                // Intussen weg uit de agenda (een synchronisatie): dan is er niets meer om te verschuiven.
                .onDisappear { if shift.move?.from.id == event.id { shift.cancel() } }
        }
    }
}

// MARK: - Geen toegang

/// Agenda zonder toegang: knop om toegang te vragen, of naar Instellingen als die geweigerd is.
struct AgendaAccessCard: View {
    let service: CalendarService

    private var denied: Bool { service.isDenied || service.status == .writeOnly }

    private func open() {
        if denied { SystemSettings.openCalendarPrivacy() } else { Task { await service.requestAccess() } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "calendar")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Ph.ink)
            HStack(alignment: .bottom, spacing: 12) {
                Text(Ph.caps("GEEN TOEGANG TOT AGENDA'S"))
                    .font(Ph.poster(28))
                    .foregroundStyle(Ph.ink)
                if Ph.isGlas {
                    Spacer(minLength: 0)
                    Button(action: open) { Image(systemName: denied ? "gearshape" : "checkmark") }
                        .buttonStyle(PhActionCircleStyle())
                        .accessibilityLabel(denied ? "Instellingen" : "Toegang geven")
                }
            }
            if !Ph.isGlas {
                Button(Ph.caps(denied ? "INSTELLINGEN" : "TOEGANG GEVEN"), action: open)
                    .buttonStyle(PhPrimaryStyle())
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .phCard()
        .padding(.horizontal, 16)
    }
}

/// Waarmee NAVIGEER bij een afspraak de route opent. De links openen de app als die er is, anders de website.
enum PhoneNavigationApp: String, CaseIterable {
    case waze, apple, google

    static let key = "phone.agenda.navigationApp"

    static var current: PhoneNavigationApp {
        PhoneNavigationApp(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .waze
    }

    var title: String {
        switch self {
        case .waze: "Waze"
        case .apple: "Kaarten"
        case .google: "Google"
        }
    }

    func url(to location: String) -> URL? {
        guard let query = location.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        switch self {
        case .waze: return URL(string: "https://waze.com/ul?q=\(query)&navigate=yes")
        case .apple: return URL(string: "https://maps.apple.com/?daddr=\(query)")
        case .google: return URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(query)&travelmode=driving")
        }
    }
}

/// Knijpen en spreiden in het uurgrid: de uren worden lager of hoger, en het tijdstip tussen je vingers blijft op zijn
/// plek. De zoom blijft bewaard (`zoom` × de gewone uurhoogte).
struct AgendaPinchZoom: ViewModifier {
    static let key = "phone.agenda.zoom"
    static let range: ClosedRange<Double> = 0.45...3.5
    @MainActor static var lastPinch = Date.distantPast
    /// Een veeg of tik die tijdens of vlak na het knijpen eindigt, is geen dag verder en opent niets.
    @MainActor static var justPinched: Bool { Date.now.timeIntervalSince(lastPinch) < 0.4 }

    @Binding var zoom: Double
    /// De zoom tijdens het knijpen, alleen in het grid: ophalen en opslaan gebeurt pas bij loslaten.
    @Binding var live: Double?
    /// De uurhoogte bij zoom 1.
    let unitHeight: CGFloat
    /// Ruimte boven het grid binnen de scrollview.
    let topInset: CGFloat

    @State private var position = ScrollPosition()
    @State private var offset: CGFloat = 0
    /// Bij het begin: zoom, het uur onder de vingers en hun hoogte in beeld.
    @State private var start: (zoom: Double, hour: CGFloat, y: CGFloat)?

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in offset = y }
            .simultaneousGesture(
                MagnifyGesture(minimumScaleDelta: 0)
                    .onChanged { value in
                        let current = live ?? zoom
                        let s = start ?? (current, (offset + value.startLocation.y - topInset) / (unitHeight * current),
                                          value.startLocation.y)
                        start = s
                        Self.lastPinch = .now
                        let z = min(max(s.zoom * value.magnification, Self.range.lowerBound), Self.range.upperBound)
                        live = z
                        position.scrollTo(y: max(0, s.hour * unitHeight * z + topInset - s.y))
                    }
                    .onEnded { _ in
                        if let live { zoom = live }
                        live = nil
                        start = nil
                        Self.lastPinch = .now
                    }
            )
    }
}
