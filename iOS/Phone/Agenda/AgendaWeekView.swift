import SwiftUI

/// Dagen als kolommen van rand tot rand: de werkweek (vijf, kleine tekst), drie dagen, of liggend de hele week met
/// zaterdag en zondag smal erachter. Links een smalle kolom met alleen het uur ("08").
struct AgendaWeekGrid: View {
    let days: [Date]
    /// Afspraken met een tijd (zonder hele dagen; GH staat hier gewoon tussen).
    let events: [AgendaEvent]
    /// Breedte per kolom ten opzichte van elkaar (nil = gelijk); liggend het weekend smal.
    var weights: [CGFloat]? = nil
    /// Een rij met de dagen boven de kolommen (3 dagen, liggend); de werkweek staand heeft de strook erboven al.
    var showsHeader = true
    /// De uurhoogte bij zoom 1.
    var unitHeight: CGFloat = AgendaDates.hourHeight
    var zoom: Binding<Double> = .constant(1)
    @State private var liveZoom: Double?
    private var hourHeight: CGFloat { unitHeight * (liveZoom ?? zoom.wrappedValue) }
    let shift: AgendaShift
    let onOpen: (AgendaEvent) -> Void
    /// Tik op een dag in de kop.
    let onSelectDay: (Date) -> Void

    private let labelWidth: CGFloat = 24
    /// De hoogte van het zichtbare raster (voor het anker bij openen).
    @State private var viewHeight: CGFloat = 0
    private let gap: CGFloat = 4
    private let columnGap: CGFloat = 1

    var body: some View {
        VStack(spacing: 0) {
            if showsHeader { dayHeaders }
            ScrollViewReader { proxy in
                ScrollView {
                    grid
                        .padding(.top, 8)
                        .padding(.bottom, 80)
                }
                .modifier(AgendaGridClip())
                .modifier(AgendaPinchZoom(zoom: zoom, live: $liveZoom, unitHeight: unitHeight, topInset: 8))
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
    }

    // MARK: Breedtes

    private var columnWeights: [CGFloat] {
        if let weights, weights.count == days.count { return weights }
        return Array(repeating: 1, count: days.count)
    }

    /// Links en breedte van elke kolom binnen `width` (zonder de urenkolom).
    private func layout(_ width: CGFloat) -> [(x: CGFloat, width: CGFloat)] {
        let weights = columnWeights
        let available = max(0, width - columnGap * CGFloat(max(0, days.count - 1)))
        let unit = available / max(1, weights.reduce(0, +))
        var x: CGFloat = 0
        return weights.map { weight in
            defer { x += weight * unit + columnGap }
            return (x, weight * unit)
        }
    }

    private var dayHeaders: some View {
        GeometryReader { geo in
            let columns = layout(max(0, geo.size.width - labelWidth - gap))
            ZStack(alignment: .topLeading) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    header(day, narrow: columns[index].width < 56)
                        .frame(width: columns[index].width, height: 26)
                        .offset(x: labelWidth + gap + columns[index].x)
                }
            }
        }
        .frame(height: 26)
        .overlay(alignment: .bottom) { PhRect().fill(Ph.line).frame(height: 1) }
    }

    private func header(_ day: Date, narrow: Bool) -> some View {
        let today = AgendaDates.isToday(day)
        let weekend = AgendaDates.isWeekend(day)
        return Button {
            onSelectDay(day)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(AgendaDates.weekdayShort(day))
                    .font(Ph.text(narrow ? 8 : 9, .semibold))
                    .phTracking(narrow ? 0.4 : 1.1)
                    .foregroundStyle(today ? Ph.onAccent : weekend ? Ph.ink3 : Ph.ink2)
                Text("\(AgendaDates.dayNumber(day))")
                    .font(Ph.poster(narrow ? 14 : 17))
                    .foregroundStyle(today ? Ph.onAccent : weekend ? Ph.ink2 : Ph.ink)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if today {
                    PhRect().fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1)))
                }
            }
            .contentShape(PhRect())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AgendaDates.dayAndMonth(day))
    }

    // MARK: Raster

    private var grid: some View {
        VStack(spacing: 0) {
            ForEach(AgendaDates.startHour..<AgendaDates.endHour, id: \.self) { hour in
                hourRow(hour)
                    .frame(height: hourHeight, alignment: .top)
                    .id(hour)
            }
            hourRow(AgendaDates.endHour)
                .frame(height: 1, alignment: .top)
        }
        .overlay(alignment: .topLeading) {
            GeometryReader { geo in
                let columns = layout(max(0, geo.size.width - labelWidth - gap))
                ZStack(alignment: .topLeading) {
                    ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                        column(day, width: columns[index].width)
                            .offset(x: labelWidth + gap + columns[index].x)
                    }
                    nowLine
                    // Het opgetilde blok over de kolommen heen: anders vallen de buren over zijn schaduw.
                    ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                        if let move = shift.move, let origin = placed(on: day).first(where: { $0.id == move.from.id }) {
                            block(origin, showing: move.to, on: day, width: columns[index].width, lifted: true)
                                .offset(x: labelWidth + gap + columns[index].x)
                        }
                    }
                    if let start = shift.move?.to.start {
                        // Je vinger ligt op de smalle kolom: het nieuwe begin staat daarom bij de uren, met de cijfers
                        // onder die van het uur.
                        AgendaTimeTag(date: start, short: true)
                            .frame(width: labelWidth + 3, height: 16, alignment: .trailing)
                            .offset(y: AgendaDates.offset(of: start, on: start, hourHeight: hourHeight) - 8)
                    }
                }
            }
        }
    }

    private func hourRow(_ hour: Int) -> some View {
        HStack(alignment: .top, spacing: gap) {
            Text(String(format: "%02d", hour))
                .font(Ph.text(9.5))
                .monospacedDigit()
                .foregroundStyle(Ph.ink3)
                .frame(width: labelWidth, alignment: .trailing)
                .offset(y: -6)
            PhRect().fill(Ph.hair).frame(height: 1)
        }
    }

    private func placed(on day: Date) -> [AgendaPlacedEvent] {
        AgendaPlacedEvent.place(events.filter { $0.overlaps(day: day) })
    }

    private func column(_ day: Date, width: CGFloat) -> some View {
        let today = AgendaDates.isToday(day)
        let height = AgendaDates.gridHeight(hourHeight)
        return ZStack(alignment: .topLeading) {
            PhRect()
                .fill((today ? (Ph.isDark ? Ph.lime.opacity(0.07) : Color.white.opacity(0.55)) : Color.clear)
                    .shadow(.inner(color: Ph.shade.opacity(0.05), radius: 1, y: 1)))
                .frame(width: width, height: height)
            ForEach(placed(on: day)) { block($0, showing: $0.event, on: day, width: width) }
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }

    /// `event` is de afspraak zelf of, opgetild, dezelfde op de tijd waar hij nu hangt.
    private func block(_ placed: AgendaPlacedEvent, showing event: AgendaEvent, on day: Date, width: CGFloat,
                       lifted: Bool = false) -> some View {
        let top = AgendaDates.offset(of: event.start, on: day, hourHeight: hourHeight)
        let bottom = AgendaDates.offset(of: event.end, on: day, hourHeight: hourHeight)
        let blockHeight = max(14, bottom - top - 2)
        let laneWidth = width / CGFloat(placed.lanes)
        let blockWidth = laneWidth * CGFloat(placed.span)
        return Group {
            if blockWidth < 34 {
                // Te smal voor tekst (liggend het weekend): alleen het blokje met de kleur van de agenda.
                if Ph.isGlas {
                    // Glas: op de witte kaart een getint rond blokje (een losse streep leest niet als afspraak).
                    PhRect(radius: 6).fill(event.color.opacity(Ph.isDark ? 0.45 : 0.32))
                        .opacity(event.end <= .now ? 0.55 : 1)
                } else {
                PhRect().fill(Ph.card)
                    .overlay(alignment: .leading) { PhRect().fill(event.color).frame(width: 3) }
                    .opacity(event.end <= .now ? 0.55 : 1)
                }
            } else {
                AgendaBlock(event: event, height: blockHeight, small: width < 110)
                    .eventLanding(title: event.title, start: event.start, accent: Ph.lime, radius: 6)
            }
        }
        // Een tik opent de afspraak; een veeg niet.
        .contentShape(PhRect())
        .onTapGesture { onOpen(event) }
        .accessibilityLabel(event.title)
        .accessibilityAddTraits(.isButton)
        .frame(width: max(0, blockWidth - 2), height: blockHeight)
        .modifier(AgendaShifting(shift: shift, origin: placed.event, event: event, hourHeight: hourHeight,
                                 radius: AgendaBlock.radius(height: blockHeight, small: width < 110 || blockWidth < 34),
                                 lifted: lifted, onOpen: onOpen))
        .offset(x: 1 + laneWidth * CGFloat(placed.lane), y: top + 1)
    }

    @ViewBuilder private var nowLine: some View {
        if days.contains(where: { AgendaDates.isToday($0) }) {
            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                let now = timeline.date
                let hours = now.timeIntervalSince(AgendaDates.startOfDay(now)) / 3600
                if hours >= Double(AgendaDates.startHour) && hours <= Double(AgendaDates.endHour) {
                    HStack(spacing: 0) {
                        PhRect(radius: 99).fill(Ph.isGlas ? Ph.lime : Ph.ink).frame(width: 6, height: 6)
                        PhRect().fill(Ph.isGlas ? Ph.lime : Ph.ink).frame(height: Ph.isGlas ? 1.5 : 2)
                    }
                    .frame(height: 6)
                    .padding(.leading, labelWidth - 2)
                    .offset(y: AgendaDates.offset(of: now, on: now, hourHeight: hourHeight) - 3)
                    .allowsHitTesting(false)
                }
            }
        }
    }
}
