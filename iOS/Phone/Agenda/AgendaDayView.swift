import SwiftUI

/// De week als strook: maandag tot en met zondag (dagnaam boven het cijfer; het weekend iets zachter), de gekozen dag in het accent, de dagen
/// die het raster toont met een lijn eronder. Pijltjes (en vegen) bladeren een week verder.
struct AgendaDayStrip: View {
    let days: [Date]
    let selected: Date
    /// De dagen die het raster nu toont (werkweek, drie dagen of één dag).
    let shown: [Date]
    let onSelect: (Date) -> Void
    let onShiftWeek: (Int) -> Void
    @Namespace private var ring

    var body: some View {
        HStack(spacing: 2) {
            arrow("chevron.left", label: "Vorige week") { onShiftWeek(-1) }
            ForEach(days, id: \.self) { day in chip(day) }
            arrow("chevron.right", label: "Volgende week") { onShiftWeek(1) }
        }
        .padding(2)
        .modifier(PhTrack())
        // Glas: de ring glijdt naar de dag die je kiest.
        .animation(Ph.isGlas ? PhMotion.slide : nil, value: selected)
    }

    private func arrow(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Ph.ink2)
                .frame(width: 22, height: 50)
                .contentShape(PhRect())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func chip(_ day: Date) -> some View {
        let on = AgendaDates.sameDay(day, selected) && shown.count == 1
        let inView = shown.contains { AgendaDates.sameDay($0, day) }
        let today = AgendaDates.isToday(day)
        let weekend = AgendaDates.isWeekend(day)
        return Button {
            onSelect(day)
        } label: {
            if Ph.isGlas {
                glasChip(day, on: on, inView: inView, today: today, weekend: weekend)
            } else {
                etiketChip(day, on: on, inView: inView, today: today, weekend: weekend)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AgendaDates.dayAndMonth(day))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Glas: alles om het getal is een rondje (nooit smaller dan hoog). Vandaag een oranje rondje, de gekozen dag een
    /// oranje ring eromheen (om vandaag met wat lucht ertussen), de dagen in beeld een zacht wit rondje.
    private func glasChip(_ day: Date, on: Bool, inView: Bool, today: Bool, weekend: Bool) -> some View {
        let chosen = AgendaDates.sameDay(day, selected)
        return VStack(spacing: 4) {
            Text(AgendaDates.weekdayShort(day))
                .font(.geist(11, .medium))
                .foregroundStyle(weekend ? Ph.ink3 : Ph.ink2)
            Text("\(AgendaDates.dayNumber(day))")
                .font(.geist(17, .semibold))
                .foregroundStyle(today ? .white : weekend && !chosen ? Ph.ink2 : Ph.ink)
                .frame(width: 34, height: 34)
                .background {
                    if today {
                        Circle().fill(Ph.lime)
                    } else if chosen {
                        Circle().fill(Ph.isDark ? Color(hex: 0x3A3B41) : .white)
                            .shadow(color: Ph.shade.opacity(Ph.isDark ? 0.5 : 0.12), radius: 3, y: 1)
                    } else if inView {
                        Circle().fill(Ph.isDark ? Color.white.opacity(0.06) : Color.white.opacity(0.55))
                    }
                }
                .overlay {
                    if chosen {
                        Circle().strokeBorder(Ph.lime, lineWidth: 2)
                            .padding(today ? -4 : 0)
                            .matchedGeometryEffect(id: "ring", in: ring)
                    }
                }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, minHeight: 60)
        .contentShape(Rectangle())
    }

    private func etiketChip(_ day: Date, on: Bool, inView: Bool, today: Bool, weekend: Bool) -> some View {
            VStack(spacing: 1) {
                Text(AgendaDates.weekdayShort(day))
                    .font(Ph.text(10, .semibold))
                    .phTracking(0.9)
                    .foregroundStyle(on ? Ph.onAccent : weekend ? Ph.ink3 : Ph.ink2)
                Text("\(AgendaDates.dayNumber(day))")
                    .font(Ph.poster(26))
                    .foregroundStyle(on ? Ph.onAccent : weekend ? Ph.ink2 : Ph.ink)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background {
                if on {
                    PhRect().fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1)))
                        .shadow(color: Ph.shade.opacity(0.18), radius: 0, y: 1)
                }
            }
            .overlay(alignment: .bottom) {
                if inView && !on {
                    PhRect().fill(Ph.lime).frame(height: 2)
                } else if today && !on {
                    PhRect().fill(Ph.ink).frame(width: 14, height: 2).padding(.bottom, 2)
                }
            }
            .contentShape(PhRect())
    }
}

/// Het uurgrid van één dag, van rand tot rand: links een smalle kolom met alleen het uur ("08"), dan de afspraken.
struct AgendaDayGrid: View {
    let day: Date
    /// Afspraken met een tijd (zonder hele dagen).
    let events: [AgendaEvent]
    /// De uurhoogte bij zoom 1.
    var unitHeight: CGFloat = AgendaDates.hourHeight
    var zoom: Binding<Double> = .constant(1)
    @State private var liveZoom: Double?
    private var hourHeight: CGFloat { unitHeight * (liveZoom ?? zoom.wrappedValue) }
    let shift: AgendaShift
    let onOpen: (AgendaEvent) -> Void
    /// Een tijd aangetikt (en eventueel versleept): een nieuwe afspraak vanaf dat begin.
    var onCreate: ((Date) -> Void)? = nil

    /// In Glas breder: Geist is breder en het label van de nu-lijn is een pil, die er helemaal in past.
    private var labelWidth: CGFloat { Ph.isGlas ? 37 : 24 }
    private let gap: CGFloat = 4
    /// Het halfdoorzichtige blokje van een nieuwe afspraak (een uur), zolang je tikt of vasthoudt.
    @State private var draft: Date?
    /// Waar in het blokje je het vastpakte: slepen houdt die plek onder je vinger.
    @State private var grab: CGFloat = 0
    /// De hoogte van het zichtbare raster (voor het anker bij openen).
    @State private var viewHeight: CGFloat = 0

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                grid
                    .padding(.top, Ph.isGlas ? 16 : 8)
                    .padding(.trailing, 2)
                    .padding(.bottom, 80)
            }
            .modifier(AgendaGridClip())
            .modifier(AgendaPinchZoom(zoom: zoom, live: $liveZoom, unitHeight: unitHeight, topInset: Ph.isGlas ? 16 : 8))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewHeight = $0 }
            .onAppear {
                let target = EventLanding.shared.arrivalHour ?? AgendaDates.scrollHour(events: events)
                Task { @MainActor in proxy.scrollTo(target, anchor: AgendaDates.anchor(rowHeight: hourHeight, in: viewHeight)) }
            }
            .onChange(of: EventLanding.shared.arrivals) {
                // Een nieuwe afspraak landt in beeld: schuif alleen als zijn uur buiten beeld staat (geen anker).
                guard let hour = EventLanding.shared.arrivalHour else { return }
                withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(hour) }
            }
        }
    }

    private var grid: some View {
        VStack(spacing: 0) {
            ForEach(AgendaDates.startHour..<AgendaDates.endHour, id: \.self) { hour in
                hourRow(hour)
                    .frame(height: hourHeight, alignment: .top)
                    // Het anker iets boven het uur: dan valt het label bij openen niet onder de dagstrook.
                    .id(hour)
            }
            hourRow(AgendaDates.endHour)
                .frame(height: 1, alignment: .top)
        }
        .contentShape(PhRect())
        .onTapGesture { location in
            guard onCreate != nil else { return }
            let start = quarter(at: location.y)
            draft = start
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(160))
                draft = nil
                onCreate?(start)
            }
        }
        .gesture(AgendaPressGesture { state, location in press(state, at: location.y) })
        .sensoryFeedback(.selection, trigger: draft)
        .overlay(alignment: .topLeading) {
            GeometryReader { geo in
                let width = max(0, geo.size.width - labelWidth - gap)
                ZStack(alignment: .topLeading) {
                    let placed = AgendaPlacedEvent.place(events)
                    ForEach(placed) { block($0, showing: $0.event, width: width) }
                    if let draft { draftBlock(draft, width: width) }
                    nowLine
                    if let move = shift.move, let origin = placed.first(where: { $0.id == move.from.id }) {
                        block(origin, showing: move.to, width: width, lifted: true)
                        AgendaTimeTag(date: move.to.start)
                            .frame(width: labelWidth, height: 16, alignment: .trailing)
                            .offset(y: AgendaDates.offset(of: move.to.start, on: day, hourHeight: hourHeight) - 8)
                    }
                }
            }
        }
    }

    private func hourRow(_ hour: Int) -> some View {
        HStack(alignment: .top, spacing: gap) {
            Text(String(format: "%02d", hour))
                .font(Ph.text(10))
                .monospacedDigit()
                .foregroundStyle(Ph.ink3)
                .frame(width: labelWidth, alignment: .trailing)
                .offset(y: -6)
            PhRect().fill(Ph.hair).frame(height: 1)
        }
    }

    /// `event` is de afspraak zelf of, opgetild, dezelfde op de tijd waar hij nu hangt.
    private func block(_ placed: AgendaPlacedEvent, showing event: AgendaEvent, width: CGFloat, lifted: Bool = false) -> some View {
        let top = AgendaDates.offset(of: event.start, on: day, hourHeight: hourHeight)
        let bottom = AgendaDates.offset(of: event.end, on: day, hourHeight: hourHeight)
        let height = max(20, bottom - top - 2)
        let laneWidth = width / CGFloat(placed.lanes)
        // Een tik opent de afspraak; een veeg die op de afspraak begint niet (dan gaat de agenda een dag verder).
        return AgendaBlock(event: event, height: height)
            .eventLanding(title: event.title, start: event.start, accent: Ph.lime, radius: min(12, height / 2))
            .contentShape(PhRect())
            .onTapGesture { onOpen(event) }
            .accessibilityAddTraits(.isButton)
        .frame(width: max(0, laneWidth * CGFloat(placed.span) - 2), height: height)
        .modifier(AgendaShifting(shift: shift, origin: placed.event, event: event, hourHeight: hourHeight,
                                 radius: AgendaBlock.radius(height: height, small: false), lifted: lifted, onOpen: onOpen))
        .offset(x: labelWidth + gap + laneWidth * CGFloat(placed.lane), y: top + 1)
    }

    /// Het kwartier waarin `y` valt, zo dat het uur nog op de dag past.
    private func quarter(at y: CGFloat) -> Date {
        let minutes = (Double(y / hourHeight) + Double(AgendaDates.startHour)) * 60
        let snapped = min(max((minutes / 15).rounded(.down) * 15, Double(AgendaDates.startHour * 60)),
                          Double(AgendaDates.endHour * 60 - 60))
        return Calendar.current.date(byAdding: .minute, value: Int(snapped), to: AgendaDates.startOfDay(day)) ?? day
    }

    /// Vasthouden: het blokje verschijnt, slepen schuift het per kwartier, loslaten opent het bewerkscherm.
    private func press(_ state: UIGestureRecognizer.State, at y: CGFloat) {
        guard let onCreate else { return }
        switch state {
        case .began:
            let start = quarter(at: y)
            grab = y - AgendaDates.offset(of: start, on: day, hourHeight: hourHeight)
            draft = start
        case .changed:
            let start = quarter(at: y - grab + hourHeight / 8)
            if start != draft { draft = start }
        case .ended:
            if let draft { onCreate(draft) }
            draft = nil
        default:
            draft = nil
        }
    }

    private func draftBlock(_ start: Date, width: CGFloat) -> some View {
        let top = AgendaDates.offset(of: start, on: day, hourHeight: hourHeight)
        let end = start.addingTimeInterval(3600)
        let shape = PhRect(radius: AgendaBlock.radius(height: hourHeight - 2, small: false))
        return Text("\(DutchDate.time(start)) – \(DutchDate.time(end))")
            .font(Ph.text(11, .semibold))
            .monospacedDigit()
            .foregroundStyle(Ph.ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(width: max(0, width - 2), height: hourHeight - 2, alignment: .topLeading)
            .background(shape.fill(Ph.lime.opacity(0.5)))
            .overlay(shape.strokeBorder(Ph.ink, lineWidth: 1.5))
            .offset(x: labelWidth + gap, y: top + 1)
            .allowsHitTesting(false)
    }

    /// De lijn van nu: inkt in Etiket, oranje in Glas.
    private var nowColor: Color { Ph.isGlas ? Ph.lime : Ph.ink }

    @ViewBuilder private var nowLine: some View {
        if AgendaDates.isToday(day) {
            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                let now = timeline.date
                let hours = now.timeIntervalSince(AgendaDates.startOfDay(now)) / 3600
                if hours >= Double(AgendaDates.startHour) && hours <= Double(AgendaDates.endHour) {
                    let hour = hours.rounded()
                    ZStack(alignment: .topLeading) {
                        if abs(hours - hour) * hourHeight < 14 {
                            // Het label valt over een uur: dat uur gaat weg, anders steken de cijfers erachter uit.
                            PhRect().fill(Ph.card).frame(width: labelWidth, height: 16)
                                .offset(y: (hour - Double(AgendaDates.startHour)) * hourHeight - 7)
                        }
                        HStack(spacing: 0) {
                            AgendaTimeTag(date: now)
                                .frame(width: labelWidth, alignment: .trailing)
                            PhRect(radius: 99).fill(nowColor).frame(width: 8, height: 8)
                            PhRect().fill(nowColor).frame(height: Ph.isGlas ? 1.5 : 2)
                        }
                        .frame(height: 16)
                        .offset(y: AgendaDates.offset(of: now, on: now, hourHeight: hourHeight) - 8)
                    }
                    .allowsHitTesting(false)
                }
            }
        }
    }
}

/// Vasthouden en slepen in het uurgrid. Een `UILongPressGestureRecognizer`: die meldt de plek al bij het begin
/// (SwiftUI's `LongPressGesture` niet), en een veeg die eerder beweegt blijft gewoon scrollen.
struct AgendaPressGesture: UIGestureRecognizerRepresentable {
    var duration = 0.2
    let action: (UIGestureRecognizer.State, CGPoint) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = duration
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        action(recognizer.state, context.converter.localLocation)
    }
}
