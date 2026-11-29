import SwiftUI

/// De week als strook: maandag tot en met zondag (het weekend iets zachter), de gekozen dag in het accent, de dagen
/// die het raster toont met een lijn eronder. Pijltjes (en vegen) bladeren een week verder.
struct AgendaDayStrip: View {
    let days: [Date]
    let selected: Date
    /// De dagen die het raster nu toont (werkweek, drie dagen of één dag).
    let shown: [Date]
    let onSelect: (Date) -> Void
    let onShiftWeek: (Int) -> Void

    var body: some View {
        HStack(spacing: 2) {
            arrow("chevron.left", label: "Vorige week") { onShiftWeek(-1) }
            ForEach(days, id: \.self) { day in chip(day) }
            arrow("chevron.right", label: "Volgende week") { onShiftWeek(1) }
        }
        .padding(2)
        .phWell()
    }

    private func arrow(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Ph.ink2)
                .frame(width: 22, height: 32)
                .contentShape(Rectangle())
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
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(AgendaDates.weekdayShort(day))
                    .font(Ph.text(9, .semibold))
                    .tracking(0.9)
                    .foregroundStyle(on ? Ph.onAccent : weekend ? Ph.ink3 : Ph.ink2)
                Text("\(AgendaDates.dayNumber(day))")
                    .font(Ph.poster(19))
                    .foregroundStyle(on ? Ph.onAccent : weekend ? Ph.ink2 : Ph.ink)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 32)
            .background {
                if on {
                    Rectangle().fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1)))
                        .shadow(color: Ph.shade.opacity(0.18), radius: 0, y: 1)
                }
            }
            .overlay(alignment: .bottom) {
                if inView && !on {
                    Rectangle().fill(Ph.lime).frame(height: 2)
                } else if today && !on {
                    Rectangle().fill(Ph.ink).frame(width: 14, height: 2).padding(.bottom, 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AgendaDates.dayAndMonth(day))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Het uurgrid van één dag, van rand tot rand: links een smalle kolom met alleen het uur ("08"), dan de afspraken.
struct AgendaDayGrid: View {
    let day: Date
    /// Afspraken met een tijd (zonder hele dagen).
    let events: [AgendaEvent]
    var hourHeight: CGFloat = AgendaDates.hourHeight
    let onOpen: (AgendaEvent) -> Void

    private let labelWidth: CGFloat = 24
    private let gap: CGFloat = 4

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                grid
                    .padding(.top, 8)
                    .padding(.trailing, 2)
                    .padding(.bottom, 80)
            }
            .onAppear {
                let target = AgendaDates.scrollHour(events: events)
                Task { @MainActor in proxy.scrollTo(target, anchor: .top) }
            }
        }
    }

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
                let width = max(0, geo.size.width - labelWidth - gap)
                ZStack(alignment: .topLeading) {
                    ForEach(AgendaPlacedEvent.place(events)) { placed in
                        block(placed, width: width)
                    }
                    nowLine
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
            Rectangle().fill(Ph.hair).frame(height: 1)
        }
    }

    private func block(_ placed: AgendaPlacedEvent, width: CGFloat) -> some View {
        let event = placed.event
        let top = AgendaDates.offset(of: event.start, on: day, hourHeight: hourHeight)
        let bottom = AgendaDates.offset(of: event.end, on: day, hourHeight: hourHeight)
        let height = max(20, bottom - top - 2)
        let laneWidth = width / CGFloat(placed.lanes)
        // Een tik opent de afspraak; een veeg die op de afspraak begint niet (dan gaat de agenda een dag verder).
        return AgendaBlock(event: event, height: height)
            .contentShape(Rectangle())
            .onTapGesture { onOpen(event) }
            .accessibilityAddTraits(.isButton)
        .frame(width: max(0, laneWidth - 2), height: height)
        .offset(x: labelWidth + gap + laneWidth * CGFloat(placed.lane), y: top + 1)
    }

    @ViewBuilder private var nowLine: some View {
        if AgendaDates.isToday(day) {
            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                let now = timeline.date
                let hours = now.timeIntervalSince(AgendaDates.startOfDay(now)) / 3600
                if hours >= Double(AgendaDates.startHour) && hours <= Double(AgendaDates.endHour) {
                    HStack(spacing: 0) {
                        Text(DutchDate.time(now))
                            .font(Ph.text(8.5, .bold))
                            .monospacedDigit()
                            .foregroundStyle(Ph.paper)
                            .padding(.horizontal, 1)
                            .padding(.vertical, 1)
                            .background(Ph.ink)
                            .fixedSize()
                            .frame(width: labelWidth, alignment: .trailing)
                        Rectangle().fill(Ph.ink).frame(width: 8, height: 8)
                        Rectangle().fill(Ph.ink).frame(height: 2)
                    }
                    .frame(height: 16)
                    .offset(y: AgendaDates.offset(of: now, on: now, hourHeight: hourHeight) - 8)
                    .allowsHitTesting(false)
                }
            }
        }
    }
}
