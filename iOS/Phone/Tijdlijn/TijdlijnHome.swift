import SwiftUI
import WerkbankCore

/// De tijdlijn van de Mac op de iPhone. De Mac zet elke dag in iCloud Drive (Werkbank/Tijdlijn/jjjj-mm-dd.json), met
/// de gesprekken van de iPhone erbij; de iPhone leest alleen.
@MainActor
@Observable
final class PhoneTimeline {
    static let shared = PhoneTimeline()

    /// Gelezen dagen; een dag zonder bestand is een lege dag.
    private(set) var days: [Date: TimelineDay] = [:]

    static func key(_ day: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private var folder: URL? { WerkbankFolder.iCloud?.appendingPathComponent("Tijdlijn", isDirectory: true) }

    /// Leest een dag (opnieuw). Staat hij nog niet op de iPhone, dan haalt iCloud hem op en wordt het nog eens geprobeerd.
    func load(_ day: Date) async {
        let start = Calendar.current.startOfDay(for: day)
        if TestMode.isOn { days[start] = TimelineTestData.day(start); return }
        await WerkbankFolder.prepare()
        guard let folder else { days[start] = TimelineDay(); return }
        let name = Self.key(start) + ".json"
        let url = folder.appendingPathComponent(name)
        let placeholder = folder.appendingPathComponent("." + name + ".icloud")
        for attempt in 0..<6 {
            let data = await Task.detached(priority: .userInitiated) { CloudFile.read(url) }.value
            if let data, let record = try? JSONDecoder().decode(TimelineDay.self, from: data) {
                days[start] = record
                return
            }
            guard FileManager.default.fileExists(atPath: placeholder.path) else { break }
            try? await Task.sleep(for: .seconds(attempt < 2 ? 1 : 2))
        }
        if days[start] == nil { days[start] = TimelineDay() }
    }

    /// Alle dagen in de map, om in te zoeken. Wat nog niet op de iPhone staat, wordt opgehaald en telt de volgende keer
    /// mee. Een voorbije dag die al gelezen is, wordt niet opnieuw gelezen.
    func allDays() async -> [(day: Date, record: TimelineDay)] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        if TestMode.isOn {
            return (0..<7).compactMap { offset in
                calendar.date(byAdding: .day, value: -offset, to: today).map { ($0, TimelineTestData.day($0)) }
            }
        }
        await WerkbankFolder.prepare()
        guard let folder else { return [] }
        let known = days
        let found = await Task.detached(priority: .userInitiated) { () -> [(day: Date, record: TimelineDay)] in
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            return names.compactMap { raw -> (day: Date, record: TimelineDay)? in
                var name = raw
                if name.hasPrefix("."), name.hasSuffix(".icloud") { name = String(name.dropFirst().dropLast(7)) }
                let parts = name.replacingOccurrences(of: ".json", with: "").split(separator: "-").compactMap { Int($0) }
                guard name.hasSuffix(".json"), parts.count == 3,
                      let day = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
                if day != today, let record = known[day] { return (day, record) }
                guard let data = CloudFile.read(folder.appendingPathComponent(name)),
                      let record = try? JSONDecoder().decode(TimelineDay.self, from: data) else { return nil }
                return (day, record)
            }
        }.value
        for (day, record) in found { days[day] = record }
        return found
    }
}

/// Eén blok op de tijdlijn: een sessie in een venster, TeamViewer, een gesprek of iets dat gekopieerd is.
private struct PhTimelineItem: Identifiable {
    enum Kind { case window, teamViewer, call, clip }
    let id: String
    let kind: Kind
    let start: Date
    let end: Date
    let title: String
    let meta: String
    let app: String

    var duration: TimeInterval { end.timeIntervalSince(start) }

    private static let palette: [UInt32] = [0xBF5AF2, 0x0A84FF, 0xFF375F, 0x2B579A, 0xFF9F0A, 0x5E5CE6, 0x32ADE6, 0xAC8E68]

    /// Een vaste kleur per app.
    var tint: Color {
        switch kind {
        case .call: Color(hex: 0x30A46C)
        case .teamViewer: Color(hex: 0x0E7AFE)
        case .clip: Ph.ink3
        case .window: Color(hex: Self.palette[Timeline.colorIndex(for: app, count: Self.palette.count)])
        }
    }

    static func items(_ day: TimelineDay) -> [PhTimelineItem] {
        var items: [PhTimelineItem] = []
        // Vensters van minstens vijf minuten; TeamViewer staat er al als eigen sessie.
        for (index, session) in Timeline.sessions(day.windows, minimum: 300, bridge: 120).enumerated()
            where session.app != "TeamViewer" {
            items.append(PhTimelineItem(id: "w\(index)", kind: .window, start: session.start, end: session.end,
                                        title: session.title.isEmpty ? session.app : session.title,
                                        meta: session.app + " · " + duration(session.duration), app: session.app))
        }
        for (index, span) in day.teamViewer.enumerated() where span.duration >= 60 {
            items.append(PhTimelineItem(id: "t\(index)", kind: .teamViewer, start: span.start, end: span.end,
                                        title: span.title.isEmpty ? "TeamViewer" : span.title,
                                        meta: "TeamViewer · " + duration(span.duration), app: "TeamViewer"))
        }
        for (index, span) in day.calls.enumerated() {
            let via = span.app == "Bellen" || span.app.isEmpty ? "Gesprek" : span.app
            items.append(PhTimelineItem(id: "c\(index)", kind: .call, start: span.start, end: span.end,
                                        title: span.title.isEmpty ? "Gesprek" : span.title,
                                        meta: via + " · " + duration(span.duration), app: via))
        }
        for (index, clip) in day.clips.enumerated() {
            let text = clip.concealed ? nil : clip.text.flatMap(Timeline.preview)
            items.append(PhTimelineItem(id: "k\(index)", kind: .clip, start: clip.time, end: clip.time,
                                        title: text.map { "Gekopieerd: " + $0 } ?? "Gekopieerd, verborgen",
                                        meta: clock(clip.time), app: clip.app))
        }
        return items.sorted { $0.start < $1.start }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) u" + (minutes % 60 == 0 ? "" : " \(minutes % 60) min")
    }

    static func clock(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "nl_NL")))
    }
}

/// De tab Tijdlijn: één dag van boven naar beneden, blokken zo hoog als ze duurden, een uurlijn bij elk nieuw uur en
/// een oranje lijn voor nu.
struct TijdlijnHome: View {
    @State private var timeline = PhoneTimeline.shared
    @State private var navigation = PhoneNavigation.shared
    @State private var day = Calendar.current.startOfDay(for: .now)
    /// Vanuit het zoeken: naar dit moment scrollen zodra de dag er is.
    @State private var target: Date?
    @Environment(\.scenePhase) private var scenePhase

    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PhHeader(eyebrow: day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)
                        .locale(Locale(identifier: "nl_NL"))),
                     title: "Tijdlijn") {
                HStack(spacing: 8) {
                    Button { move(-1) } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(PhIconButtonStyle())
                        .accessibilityLabel("Vorige dag")
                    Button { move(1) } label: { Image(systemName: "chevron.right") }
                        .buttonStyle(PhIconButtonStyle())
                        .accessibilityLabel("Volgende dag")
                        .disabled(isToday)
                        .opacity(isToday ? 0.4 : 1)
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    content
                        .padding(.horizontal, PhSize.pad)
                        .padding(.top, 4)
                        .padding(.bottom, 16)
                }
                .refreshable { await timeline.load(day) }
                .onChange(of: "\(target?.timeIntervalSince1970 ?? 0)|\(timeline.days[day] != nil)") { scroll(proxy) }
                .onAppear { scroll(proxy) }
            }
        }
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .phScreen()
        .task(id: day) { await timeline.load(day) }
        .onAppear(perform: openRequested)
        .onChange(of: navigation.timelineDay) { openRequested() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, isToday { Task { await timeline.load(day) } }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let record = timeline.days[day] {
            let items = PhTimelineItem.items(record)
            if items.isEmpty {
                Text("Niets vastgelegd")
                    .font(Ph.text(PhSize.body)).foregroundStyle(Ph.ink2)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            } else {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    rows(items, now: isToday ? context.date : nil)
                }
            }
        } else {
            ProgressView().tint(Ph.ink2).frame(maxWidth: .infinity).padding(.top, 40)
        }
    }

    private enum Row: Identifiable {
        case hour(Int)
        case now(Date)
        case item(PhTimelineItem)

        var id: String {
            switch self {
            case .hour(let hour): "h\(hour)"
            case .now: "nu"
            case .item(let item): item.id
            }
        }
    }

    private func rows(_ items: [PhTimelineItem], now: Date?) -> some View {
        let calendar = Calendar.current
        var rows: [Row] = []
        var lastHour = -1
        var nowPlaced = now == nil
        for item in items {
            if let now, !nowPlaced, item.start > now { rows.append(.now(now)); nowPlaced = true }
            let hour = calendar.component(.hour, from: item.start)
            if hour > lastHour { rows.append(.hour(hour)); lastHour = hour }
            rows.append(.item(item))
        }
        if let now, !nowPlaced { rows.append(.now(now)) }
        return LazyVStack(alignment: .leading, spacing: 6) {
            ForEach(rows) { row in
                switch row {
                case .hour(let hour): hourLine(hour)
                case .now(let date): nowLine(date)
                case .item(let item): block(item)
                }
            }
        }
    }

    private func hourLine(_ hour: Int) -> some View {
        HStack(spacing: 8) {
            Text(String(format: "%02d:00", hour))
                .font(Ph.text(12, .medium)).monospacedDigit()
                .foregroundStyle(Ph.ink2)
                .frame(width: 44, alignment: .trailing)
            Rectangle().fill(Ph.line).frame(height: 1)
        }
        .padding(.top, 4)
        .accessibilityHidden(true)
    }

    private func nowLine(_ date: Date) -> some View {
        HStack(spacing: 6) {
            Text(PhTimelineItem.clock(date))
                .font(Ph.text(12, .semibold)).monospacedDigit()
                .foregroundStyle(Ph.lime)
                .frame(width: 44, alignment: .trailing)
            Circle().fill(Ph.lime).frame(width: 8, height: 8)
            Capsule().fill(Ph.lime).frame(height: 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Nu, \(PhTimelineItem.clock(date))")
    }

    private func block(_ item: PhTimelineItem) -> some View {
        // Zo hoog als het duurde (96 per uur), minstens één regel en hooguit iets meer dan twee uur.
        let height = item.kind == .clip ? 40 : min(220, max(44, item.duration / 60 * 1.6))
        let tall = height >= 56
        let layout = tall ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                          : AnyLayout(HStackLayout(spacing: 8))
        return HStack(alignment: tall ? .top : .center, spacing: 9) {
            icon(item)
            layout {
                Text(item.title)
                    .font(Ph.text(14, .semibold))
                    .foregroundStyle(Ph.ink)
                    .lineLimit(tall ? 2 : 1)
                    .frame(maxWidth: tall ? .infinity : nil, alignment: .leading)
                if !tall { Spacer(minLength: 0) }
                Text(item.meta)
                    .font(Ph.text(12)).monospacedDigit()
                    .foregroundStyle(Ph.ink2)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, tall ? 9 : 0)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: tall ? .topLeading : .leading)
        .background {
            if item.kind == .clip { PhGlass(radius: 16, lifted: false) } else { PhRect(radius: 16).fill(Ph.card) }
        }
        .shadow(color: Ph.shade.opacity(item.kind == .clip ? 0 : (Ph.isDark ? 0.35 : 0.06)), radius: 8, y: 3)
        .padding(.leading, 52)
        .accessibilityElement(children: .combine)
    }

    private func icon(_ item: PhTimelineItem) -> some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous).fill(item.tint)
            .frame(width: 24, height: 24)
            .overlay {
                switch item.kind {
                case .call: Image(systemName: "phone.fill").font(.system(size: 11, weight: .semibold))
                case .clip: Image(systemName: "doc.on.clipboard").font(.system(size: 11, weight: .semibold))
                default: Text(String(item.app.prefix(1)).uppercased()).font(Ph.text(12, .semibold))
                }
            }
            .foregroundStyle(.white)
            .accessibilityHidden(true)
    }

    private func move(_ step: Int) {
        guard let next = Calendar.current.date(byAdding: .day, value: step, to: day) else { return }
        day = min(Calendar.current.startOfDay(for: .now), next)
    }

    /// Vanuit het zoeken: naar de dag van de treffer.
    private func openRequested() {
        guard let requested = navigation.timelineDay else { return }
        day = Calendar.current.startOfDay(for: requested)
        target = requested
        navigation.timelineDay = nil
    }

    /// Het blok waar het gezochte moment in valt (of het eerste daarna) in het midden.
    private func scroll(_ proxy: ScrollViewProxy) {
        guard let target, Calendar.current.isDate(target, inSameDayAs: day), let record = timeline.days[day] else { return }
        let items = PhTimelineItem.items(record)
        guard let item = items.first(where: { $0.end >= target }) ?? items.last else { return }
        self.target = nil
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(PhMotion.slide) { proxy.scrollTo(item.id, anchor: .center) }
        }
    }
}
