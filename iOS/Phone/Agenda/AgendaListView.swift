import SwiftUI
import WerkbankCore

/// De lijst: wat er de komende veertien dagen staat, per dag met een kop die blijft staan (vandaag limoen).
/// GH-afspraken staan ertussen als kleine regel.
struct AgendaListView: View {
    static let dayCount = 14

    /// Alle afspraken van vandaag tot en met dag 14 (met GH).
    let events: [AgendaEvent]
    let onOpen: (AgendaEvent) -> Void

    private struct DayGroup: Identifiable {
        let day: Date
        let events: [AgendaEvent]
        var id: Date { day }
    }

    private var groups: [DayGroup] {
        let today = AgendaDates.startOfDay(.now)
        return (0..<Self.dayCount).compactMap { offset in
            let day = AgendaDates.adding(days: offset, to: today)
            let dayEvents = events.filter { $0.overlaps(day: day) }
                .sorted { a, b in
                    if a.isAllDay != b.isAllDay { return a.isAllDay }
                    return a.start < b.start
                }
            return dayEvents.isEmpty ? nil : DayGroup(day: day, events: dayEvents)
        }
    }

    var body: some View {
        let groups = self.groups
        ScrollView {
            if groups.isEmpty {
                PhCaps(text: Ph.empty("Geen afspraken"), size: 11, color: Ph.ink3)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .phCard()
                    .padding(.horizontal, 16)
            } else {
                // Glas: koppen niet vastgezet, dan kunnen ze doorzichtig boven de kaarten staan.
                LazyVStack(spacing: 0, pinnedViews: Ph.isGlas ? [] : [.sectionHeaders]) {
                    ForEach(groups) { group in
                        Section {
                            rows(group)
                                .padding(.bottom, 10)
                        } header: {
                            header(group)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
    }

    // MARK: Kop per dag

    private func label(_ day: Date) -> String {
        let calendar = AgendaDates.calendar
        if calendar.isDateInToday(day) { return "VANDAAG" }
        if calendar.isDateInTomorrow(day) { return "MORGEN" }
        return AgendaDates.dayTitle(day).split(separator: " ").first.map(String.init) ?? ""
    }

    private func sub(_ day: Date) -> String {
        let calendar = AgendaDates.calendar
        if calendar.isDateInToday(day) || calendar.isDateInTomorrow(day) {
            return DutchDate.weekdayAndDay(day).phCaps
        }
        return DutchDate.short(day).phCaps
    }

    @ViewBuilder private func header(_ group: DayGroup) -> some View {
        if Ph.isGlas { glasHeader(group) } else { etiketHeader(group) }
    }

    /// Glas: een kop boven de kaart, zonder band; vandaag oranje.
    private func glasHeader(_ group: DayGroup) -> some View {
        let today = AgendaDates.isToday(group.day)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label(group.day).phCaps)
                .font(.geist(20, .semibold))
                .tracking(-0.5)
                .foregroundStyle(today ? Ph.lime : Ph.ink)
            Text(sub(group.day).phCaps)
                .font(.geist(13, .medium))
                .foregroundStyle(Ph.ink2)
            Spacer(minLength: 8)
            Text("\(group.events.count)")
                .font(.geist(13, .medium))
                .foregroundStyle(Ph.ink3)
        }
        // Glas: de dag lijnt met de rand van zijn kaart.
        .padding(.horizontal, Ph.isGlas ? 0 : 6)
        .padding(.top, 8)
        .padding(.bottom, Ph.isGlas ? 6 : 0)
        .frame(minHeight: 34, alignment: .bottom)
    }

    private func etiketHeader(_ group: DayGroup) -> some View {
        let today = AgendaDates.isToday(group.day)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label(group.day))
                .font(Ph.poster(20))
                .foregroundStyle(today ? Ph.onAccent : Ph.ink)
            PhCaps(text: sub(group.day), size: 10.5, color: today ? Ph.onAccent : Ph.ink2)
            Spacer(minLength: 8)
            PhCaps(text: "\(group.events.count)", size: 10.5, color: today ? Ph.onAccent : Ph.ink2)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background {
            if today {
                PhRect().fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1)))
                    .shadow(color: Ph.shade.opacity(0.14), radius: 3, y: 2)
            } else {
                PhRect().fill(Ph.paper)
            }
        }
        .overlay(alignment: .bottom) { PhRect().fill(Ph.ink).frame(height: 1) }
    }

    // MARK: Regels

    /// Afspraken van de dag; vandaag met een lijn "nu" voor de eerste afspraak die nog moet beginnen.
    private func rows(_ group: DayGroup) -> some View {
        let today = AgendaDates.isToday(group.day)
        let now = Date()
        let nowIndex: Int? = today
            ? (group.events.firstIndex { !$0.isAllDay && $0.start >= now } ?? group.events.count)
            : nil
        return VStack(spacing: 0) {
            ForEach(Array(group.events.enumerated()), id: \.element.id) { index, event in
                if index == nowIndex { nowLine(now) }
                Button {
                    onOpen(event)
                } label: {
                    eventRow(event, on: group.day, last: index == group.events.count - 1)
                }
                .buttonStyle(.plain)
            }
            if nowIndex == group.events.count { nowLine(now) }
        }
        // Glas: lucht boven en onder, en geen lijn die buiten de ronde hoek steekt.
        .padding(.vertical, Ph.isGlas ? 6 : 0)
        .clipShape(PhRect(radius: Ph.isGlas ? PhSize.card : 0))
        .phCard()
    }

    private func nowLine(_ now: Date) -> some View {
        HStack(spacing: 0) {
            Text(DutchDate.time(now))
                .font(Ph.text(10, .semibold))
                .monospacedDigit()
                .foregroundStyle(Ph.isGlas ? Ph.lime : Ph.ink)
                .padding(.leading, Ph.isGlas ? 16 : 10)
                .frame(width: Ph.isGlas ? 60 : 54, alignment: .leading)
            // Glas: oranje, met een rondje (zoals de nu-lijn in het raster).
            PhRect(radius: 99).fill(Ph.isGlas ? Ph.lime : Ph.ink).frame(width: 7, height: 7)
            PhRect().fill(Ph.isGlas ? Ph.lime : Ph.ink).frame(height: Ph.isGlas ? 1.5 : 2)
                .padding(.trailing, Ph.isGlas ? 16 : 0)
        }
        .frame(height: Ph.isGlas ? 20 : 14)
        .accessibilityLabel("Nu \(DutchDate.time(now))")
    }

    /// Begin en einde voor deze dag: een afspraak die op een andere dag begint of eindigt krijgt een streepje.
    private func times(_ event: AgendaEvent, on day: Date) -> (start: String, end: String) {
        if event.isAllDay { return Ph.isGlas ? ("Hele", "dag") : ("HELE", "DAG") }
        let start = AgendaDates.sameDay(event.start, day) ? DutchDate.time(event.start) : "–"
        let end = AgendaDates.sameDay(event.end, day) ? DutchDate.time(event.end) : "–"
        return (start, end)
    }

    private func eventRow(_ event: AgendaEvent, on day: Date, last: Bool = false) -> some View {
        let time = times(event, on: day)
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(time.start)
                    .font(Ph.text(13, .semibold))
                    .foregroundStyle(Ph.ink)
                Text(time.end)
                    .font(Ph.text(11))
                    .foregroundStyle(Ph.ink3)
            }
            .monospacedDigit()
            .lineLimit(1)
            .padding(.leading, Ph.isGlas ? 16 : 10)
            .frame(width: Ph.isGlas ? 60 : 54, alignment: .leading)
            if Ph.isGlas {
                Capsule().fill(event.color).frame(width: 4, height: 30)
            } else {
            PhRect()
                .fill(event.color)
                .frame(width: 4, height: 30)
                .overlay(PhRect().strokeBorder(Ph.ink.opacity(0.25), lineWidth: 1))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(Ph.text(13.5, .semibold))
                    .foregroundStyle(Ph.ink)
                    .lineLimit(1)
                Text(event.location ?? event.calendarTitle)
                    .font(Ph.text(11.5))
                    .foregroundStyle(Ph.ink2)
                    .lineLimit(1)
            }
            .padding(.leading, 10)
            .padding(.trailing, 12)
            Spacer(minLength: 0)
        }
        .frame(height: Ph.isGlas ? 50 : 46)
        .overlay(alignment: .bottom) {
            // Glas: een lijn alleen tússen de regels.
            PhRect().fill(Ph.hair.opacity(Ph.isGlas && last ? 0 : 1)).frame(height: 1)
                .padding(.leading, Ph.isGlas ? 16 : 0)
        }
        .opacity(event.end <= .now ? 0.5 : 1)
        .contentShape(PhRect())
    }
}
