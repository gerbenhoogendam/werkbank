import AppKit
import SwiftUI
import WerkbankCore

/// Een keuzeknopje (of vinkje) dat zelf de toetsfocus krijgt: Tab gaat erheen, ook zonder toetsenbordnavigatie in
/// Systeeminstellingen, en Enter of spatie kiest het.
struct KeyChip: View {
    let title: String
    let isOn: Bool
    /// Als vinkje getekend (Hele dag) in plaats van als knopje.
    var checkbox = false
    var onFocus: (Bool) -> Void = { _ in }
    let action: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        let glas = ThemeStore.shared.look == .glas
        Group { if glas { glassLabel } else { label } }
            .contentShape(Rectangle())
            // In Glas vangt het glas zelf de klik (een gebaar van de knop gaat voor dit gebaar); de tekst naast het
            // vinkje valt hierop terug.
            .onTapGesture(perform: action)
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .onChange(of: focused) { _, now in onFocus(now) }
            .onKeyPress(.return) { action(); return .handled }
            .onKeyPress(.space) { action(); return .handled }
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: glas && !checkbox ? 16 : min(6, MailModeMetrics.radius) + 2, style: .continuous)
                        .strokeBorder(ThingsColor.textPrimary, lineWidth: 2)
                        .padding(-3)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { action() }
    }

    /// Glas: knopjes als helder glas, gekozen als getint accent; het vinkje als GlassCheckbox.
    @ViewBuilder private var glassLabel: some View {
        if checkbox {
            HStack(spacing: 8) {
                GlassCheckbox(isOn: Binding(get: { isOn }, set: { if $0 != isOn { action() } }), box: 18)
                Text(title)
                    .font(.werk(size: 13))
                    .foregroundStyle(ThingsColor.textPrimary)
            }
            .padding(.vertical, 2)
        } else {
            GlassHost(material: isOn ? .tinted(ThemeStore.shared.rgb(.accent)) : .clear(tint: 0.6), height: 26,
                      action: action) { _ in
                Text(title)
                    .font(.werk(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .foregroundStyle(isOn ? ThingsColor.onAccent : ThingsColor.textPrimary)
            }
        }
    }

    @ViewBuilder private var label: some View {
        let etiket = ThemeStore.shared.look == .etiket
        let puls = ThemeStore.shared.look == .puls
        let onFill = puls ? Puls.groen.solid : (etiket ? Etiket.lime : ThingsColor.accent)
        if checkbox {
            let shape = RoundedRectangle(cornerRadius: etiket ? 0 : min(4, ThingsMetrics.cardRadius), style: .continuous)
            HStack(spacing: 7) {
                ZStack {
                    shape.fill(isOn ? onFill : Color.clear)
                    if isOn {
                        Image(systemName: "checkmark")
                            .font(.werk(size: 10, weight: .bold))
                            .foregroundStyle(etiket ? Etiket.ink : ThingsColor.onAccent)
                    } else {
                        shape.strokeBorder(etiket ? ThingsColor.textPrimary : ThingsColor.textSecondary, lineWidth: 1)
                    }
                }
                .frame(width: 16, height: 16)
                Text(title)
                    .font(.werk(size: 13))
                    .foregroundStyle(ThingsColor.textPrimary)
            }
            .padding(.vertical, 2)
        } else {
            let shape = RoundedRectangle(cornerRadius: puls ? 13 : min(6, MailModeMetrics.radius), style: .continuous)
            Text(title)
                .font(.werk(size: etiket ? 10.5 : 11.5, weight: puls || etiket ? .semibold : .medium))
                .tracking(etiket ? 0.8 : 0)
                .textCase(etiket ? .uppercase : nil)
                .lineLimit(1)
                .foregroundStyle(isOn ? (etiket ? Etiket.ink : ThingsColor.onAccent) : ThingsColor.textPrimary)
                .padding(.horizontal, puls ? 11 : 9)
                .frame(height: puls ? 26 : 24)
                .background(shape.fill(isOn ? onFill : (puls ? Puls.track : (etiket ? Color.clear : ThingsColor.cardBackground))))
                .overlay(shape.strokeBorder(isOn || puls ? Color.clear : ThingsColor.separator))
        }
    }
}

/// Een draaiende rol, zelf gebouwd naar het idee van "Date Reel" (Liquid Glass UI): de gekozen waarde staat in het
/// midden op de lens, de waarden erboven en eronder draaien weg en vervagen. Scrollen (muis of trackpad) en klikken
/// op een waarde kiest; met de focus (Tab) gaan pijltjes een stap (omhoog is later), PageUp/PageDown vijf, Home/End
/// naar het begin of eind, en typen springt naar de dichtstbijzijnde waarde die erop past ("14", "dec", "vr").
/// Teken hem in een `ReelBox`.
struct Reel<Value: Hashable>: View {
    let values: [Value]
    @Binding var selection: Value
    let label: (Value) -> String
    var focusOnAppear = false
    var onFocus: (Bool) -> Void = { _ in }

    /// De stand van de rol in rijen (de index die in het midden staat, tijdens draaien met een fractie).
    @State private var offset: Double
    /// Na de laatste scrolltik (ook de nadraai van het trackpad) landt de rol op de dichtstbijzijnde waarde.
    @State private var settle: Task<Void, Never>?
    @FocusState private var focused: Bool
    /// Wat je net typte; na een tel pauze begint het opnieuw.
    @State private var typed = ""
    @State private var typedAt = Date.distantPast

    init(_ values: [Value], selection: Binding<Value>, focusOnAppear: Bool = false,
         onFocus: @escaping (Bool) -> Void = { _ in }, label: @escaping (Value) -> String) {
        self.values = values
        _selection = selection
        self.label = label
        self.focusOnAppear = focusOnAppear
        self.onFocus = onFocus
        _offset = State(initialValue: Double(values.firstIndex(of: selection.wrappedValue) ?? 0))
    }

    private var index: Int { values.firstIndex(of: selection) ?? 0 }

    var body: some View {
        ReelFace(offset: offset, count: values.count, label: { label(values[$0]) }, tap: { i in
            focused = true
            land(on: i)
        })
        .frame(maxWidth: .infinity)
        .frame(height: ReelStyle.height)
        .contentShape(Rectangle())
        .background(ScrollCatcher(onScroll: scrolled))
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { step(1) }
        .onKeyPress(.downArrow) { step(-1) }
        .onKeyPress(.pageUp) { step(5) }
        .onKeyPress(.pageDown) { step(-5) }
        .onKeyPress(.home) { land(on: 0); return .handled }
        .onKeyPress(.end) { land(on: values.count - 1); return .handled }
        .onKeyPress(characters: .alphanumerics) { press in type(press.characters) }
        .onChange(of: focused) { _, now in onFocus(now) }
        .onChange(of: selection) { _, _ in
            // Van buitenaf gezet (een ander begin schuift het einde mee): de rol draait mee.
            if settle == nil, Int(offset.rounded()) != index {
                withAnimation(.snappy(duration: 0.3)) { offset = Double(index) }
            }
        }
        // Er kwam een waarde bij (een minuut buiten de stappen van 5): de rol blijft op de keuze.
        .onChange(of: values) { _, _ in if settle == nil { offset = Double(index) } }
        .onAppear {
            if focusOnAppear { DispatchQueue.main.async { focused = true } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityValue(label(selection))
        .accessibilityAdjustableAction { direction in
            _ = step(direction == .increment ? 1 : -1)
        }
    }

    private func clamp(_ i: Int) -> Int { min(max(i, 0), values.count - 1) }

    private func scrolled(_ event: NSEvent) {
        guard !values.isEmpty else { return }
        if !focused { focused = true }
        if event.hasPreciseScrollingDeltas {
            let next = offset - Double(event.scrollingDeltaY) / Double(ReelStyle.row)
            offset = min(max(next, -0.4), Double(values.count - 1) + 0.4)
        } else if event.scrollingDeltaY != 0 {
            let next = clamp(Int(offset.rounded()) + (event.scrollingDeltaY < 0 ? 1 : -1))
            withAnimation(.snappy(duration: 0.2)) { offset = Double(next) }
        }
        settle?.cancel()
        settle = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled else { return }
            land(on: Int(offset.rounded()))
        }
    }

    private func land(on i: Int) {
        guard !values.isEmpty else { return }
        settle?.cancel()
        settle = nil
        let target = clamp(i)
        withAnimation(.snappy(duration: 0.3)) { offset = Double(target) }
        if values[target] != selection { selection = values[target] }
    }

    /// Typen: de waarde die het dichtst bij de huidige ligt en past. Alleen cijfers en alleen getallen in de rol: het
    /// getal dat er het dichtst bij ligt (14 in minuten per 5 wordt 15).
    private func type(_ characters: String) -> KeyPress.Result {
        guard !values.isEmpty else { return .ignored }
        let now = Date()
        typed = now.timeIntervalSince(typedAt) < 1 ? typed + characters.lowercased() : characters.lowercased()
        typedAt = now
        let labels = values.map { label($0).lowercased() }
        let here = Int(offset.rounded())
        let numbers = labels.compactMap { Int($0) }
        if let target = ReelMatch.index(typed: typed, labels: labels, near: here)
            ?? (numbers.count == labels.count ? ReelMatch.nearestNumber(typed: typed, numbers: numbers) : nil) {
            land(on: target)
            return .handled
        }
        // Past niets meer met wat ervoor stond: opnieuw met alleen de laatste toets.
        if typed.count > characters.count, let target = ReelMatch.index(typed: characters.lowercased(), labels: labels, near: here) {
            typed = characters.lowercased()
            land(on: target)
        }
        return .handled
    }

    private func step(_ by: Int) -> KeyPress.Result {
        guard !values.isEmpty else { return .ignored }
        land(on: Int(offset.rounded()) + by)
        return .handled
    }
}

/// De trommel zelf; animeerbaar, zodat de rijen bij landen over de trommel draaien en niet recht schuiven.
private struct ReelFace: View, Animatable {
    var offset: Double
    let count: Int
    let label: (Int) -> String
    let tap: (Int) -> Void

    var animatableData: Double {
        get { offset }
        set { offset = newValue }
    }

    var body: some View {
        let row = Double(ReelStyle.row)
        // Elke rij 20° verder op de trommel; de straal zo dat de buren een rij verderop staan.
        let radius = row / sin(.pi / 9)
        let near = min(max(Int(offset.rounded()), 0), max(count - 1, 0))
        ZStack {
            ForEach(Array(max(0, near - 3)...max(0, min(count - 1, near + 3))), id: \.self) { i in
                let angle = max(-85, min(85, (Double(i) - offset) * 20))
                Text(label(i))
                    .font(.werk(size: 13.5, weight: i == near ? .semibold : .regular))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(i == near ? ReelStyle.lensInk : ThingsColor.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: row)
                    .contentShape(Rectangle())
                    .onTapGesture { tap(i) }
                    .rotation3DEffect(.degrees(-angle), axis: (x: 1, y: 0, z: 0), perspective: 0.4)
                    .opacity(max(0, 1 - abs(angle) / 20 * 0.3))
                    .offset(y: radius * sin(angle * .pi / 180))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(count == 0 ? 0 : 1)
    }
}

/// Vangt scrollen (muiswiel en trackpad) boven de rol, zodat de editor eronder niet meescrolt. Klikken gaan erdoor.
struct ScrollCatcher: NSViewRepresentable {
    let onScroll: (NSEvent) -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.onScroll = onScroll
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) { view.onScroll = onScroll }

    static func dismantleNSView(_ view: CatcherView, coordinator: ()) { view.stop() }

    final class CatcherView: NSView {
        var onScroll: ((NSEvent) -> Void)?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      self.bounds.contains(self.convert(event.locationInWindow, from: nil)) else { return event }
                MainActor.assumeIsolated { self.onScroll?(event) }
                return nil
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}

/// Het vak om een of meer rollen: de lens in het midden, boven en onder vervagend. Glas: een wit pilletje in de
/// goot (zoals de keuze van GlassTabs); Etiket: een limoen balk met inkt; anders de selectiekleur.
struct ReelBox<Content: View>: View {
    var focused = false
    @ViewBuilder var content: Content

    var body: some View {
        let look = ThemeStore.shared.look
        let shape = RoundedRectangle(cornerRadius: MailModeMetrics.radius, style: .continuous)
        HStack(spacing: 2) { content }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .background(alignment: .center) { lens.padding(.horizontal, 4) }
            .mask(LinearGradient(stops: [.init(color: .black.opacity(0.15), location: 0), .init(color: .black, location: 0.32),
                                         .init(color: .black, location: 0.68), .init(color: .black.opacity(0.15), location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .frame(height: ReelStyle.height)
            .background(shape.fill(look == .glas ? GlassPalette(dark: ThemeStore.shared.isDark).well : ThingsColor.cardBackground))
            // Glas: het actieve wiel heeft een rand in het accent (oranje), niet in zwart.
            .overlay(shape.strokeBorder(focused ? (look == .glas ? ThingsColor.running : ThingsColor.textPrimary)
                                                : ThingsColor.separator, lineWidth: focused ? 1.5 : 1))
    }

    @ViewBuilder private var lens: some View {
        let height = ReelStyle.row + 4
        switch ThemeStore.shared.look {
        case .glas:
            let dark = ThemeStore.shared.isDark
            RoundedRectangle(cornerRadius: height / 2, style: .continuous)
                .fill(dark ? Color.white.opacity(0.14) : Color.white)
                .shadow(color: .black.opacity(dark ? 0.4 : 0.1), radius: 3, y: 1.5)
                .overlay(RoundedRectangle(cornerRadius: height / 2, style: .continuous).strokeBorder(ThingsColor.separator))
                .frame(height: height)
        case .etiket:
            Rectangle().fill(Etiket.lime).frame(height: height)
        default:
            RoundedRectangle(cornerRadius: min(6, MailModeMetrics.radius), style: .continuous)
                .fill(ThingsColor.selection).frame(height: height)
        }
    }

}

/// Datum en/of tijd als rollen in één vak: in Glas de plaats van de systeemkiezer (Inplannen, Opvolgen, Dag afsluiten,
/// Later versturen, Van/Tot). Tab gaat van rol naar rol; scrollen, pijltjes en typen draaien.
struct DateReel: View {
    enum Parts { case date, time, dateAndTime }

    @Binding var date: Date
    var parts: Parts = .dateAndTime
    /// Niet eerder dan / niet later dan (dagen erbuiten staan niet op de rol; een tijd ervoor wordt de grens).
    var from: Date? = nil
    var through: Date? = nil
    var minuteStep = 5
    /// Smaller dan de vaste breedte (in een smalle kolom).
    var width: CGFloat? = nil
    /// Meteen de focus op de eerste rol (typen en pijltjes werken direct).
    var focusOnAppear = false
    @State private var focus: Set<String> = []

    var body: some View {
        ReelBox(focused: !focus.isEmpty) {
            if parts != .time {
                dayReel.frame(minWidth: width == nil ? 104 : nil)
            }
            if parts == .dateAndTime { Spacer(minLength: 2).frame(maxWidth: 10) }
            if parts != .date {
                Reel(Array(0..<24), selection: hour, focusOnAppear: focusOnAppear && parts == .time,
                     onFocus: note("u")) { String(format: "%02d", $0) }
                ReelStyle.text(":")
                Reel(minutes, selection: minute, onFocus: note("m")) { String(format: "%02d", $0) }
            }
        }
        .frame(width: width ?? (parts == .date ? 150 : (parts == .time ? 112 : 250)))
    }

    private var calendar: Calendar { Calendar.current }

    private func set(_ new: Date) {
        var value = new
        if let from, value < from { value = from }
        if let through, value > through { value = through }
        if value != date { date = value }
    }

    private var dayReel: some View {
        let today = calendar.startOfDay(for: Date())
        let offset = { (d: Date) in calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: d)).day ?? 0 }
        let current = offset(date)
        let low = from.map(offset) ?? min(-370, current - 30)
        let high = through.map(offset) ?? max(730, current + 30)
        let range = min(low, current)...max(high, current)
        let selection = Binding<Int>(get: { offset(date) }, set: { new in
            set(calendar.date(byAdding: .day, value: new - offset(date), to: date) ?? date)
        })
        return Reel(Array(range), selection: selection, focusOnAppear: focusOnAppear, onFocus: note("d")) { n in
            Self.dayLabel(calendar.date(byAdding: .day, value: n, to: today) ?? today)
        }
    }

    private var hour: Binding<Int> {
        Binding(get: { calendar.component(.hour, from: date) }, set: { h in
            if let new = calendar.date(bySettingHour: h, minute: calendar.component(.minute, from: date), second: 0, of: date) { set(new) }
        })
    }

    private var minute: Binding<Int> {
        Binding(get: { calendar.component(.minute, from: date) }, set: { m in
            if let new = calendar.date(bySettingHour: calendar.component(.hour, from: date), minute: m, second: 0, of: date) { set(new) }
        })
    }

    /// Minuten per stap, plus de minuut die er nu staat als die er niet in past.
    private var minutes: [Int] {
        Set(Array(stride(from: 0, to: 60, by: max(1, minuteStep))) + [calendar.component(.minute, from: date)]).sorted()
    }

    private func note(_ name: String) -> (Bool) -> Void {
        { focused in if focused { focus.insert(name) } else { focus.remove(name) } }
    }

    private static let dayFormat: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "nl_NL")
        formatter.dateFormat = "EEEEEE d MMM"
        return formatter
    }()

    static func dayLabel(_ date: Date) -> String {
        let text = dayFormat.string(from: date).replacingOccurrences(of: ".", with: "")
        let year = Calendar.current.component(.year, from: date)
        return year == Calendar.current.component(.year, from: Date()) ? text : "\(text) \(year)"
    }
}

enum ReelStyle {
    static let row: CGFloat = 22
    static let height: CGFloat = 104
    /// Tekst op de lens: inkt op limoen in Etiket.
    static var lensInk: Color { ThemeStore.shared.look == .etiket ? Etiket.ink : ThingsColor.textPrimary }

    /// Wat er tussen of naast de rollen staat (de dubbele punt), op de hoogte van de lens.
    static func text(_ text: String) -> some View {
        Text(text)
            .font(.werk(size: 13.5, weight: .semibold))
            .foregroundStyle(lensInk)
    }
}

/// De dag waar een afspraak naartoe gaat, naast de editor: de andere afspraken van die dag en de nieuwe ertussen,
/// zodat je ziet of hij overlapt.
struct DayPreviewPanel: View {
    let preview: EventDetailStore.DayPreview

    @AppStorage(SettingsKey.hiddenCalendars) private var disabledRaw = ""

    private struct Block: Identifiable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let color: Color
        /// De afspraak zelf, voor hetzelfde blokje als in de agenda; nil voor de nieuwe.
        var event: AgendaEvent? = nil
        var isNew: Bool { event == nil }
    }

    var body: some View {
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: preview.start)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
        let others = CalendarService.shared
            .events(from: dayStart, to: dayEnd, hiddenCalendarIDs: AppSettings.parseHidden(disabledRaw))
            .filter { !$0.isAllDay && $0.id != preview.excludeID }
            .map { Block(id: $0.id, title: $0.title, start: max($0.start, dayStart), end: min($0.end, dayEnd),
                         color: $0.color, event: $0) }
        let mine = Block(id: "nieuw", title: preview.title.isEmpty ? "Nieuwe afspraak" : preview.title,
                         start: preview.start, end: max(preview.end, preview.start.addingTimeInterval(900)),
                         color: ThingsColor.accent)
        let blocks = others + [mine]
        let slots = EventLayout.assign(blocks.map { ($0.start, $0.end) })
        let overlaps = others.filter { $0.start < mine.end && $0.end > mine.start }.count
        let hours = hourRange(blocks, dayStart: dayStart)

        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                let day = preview.start.formatted(.dateTime.weekday(.wide).day().month(.wide)
                    .locale(Locale(identifier: "nl_NL")))
                // Etiket: de dag als kop in smalle kapitalen, zoals AGENDA; anders gewoon met een hoofdletter.
                if ThemeStore.shared.look == .etiket {
                    Text(day.uppercased())
                        .font(.werkPoster(size: 24))
                        .foregroundStyle(ThingsColor.textPrimary)
                } else {
                    Text(day.prefix(1).uppercased() + day.dropFirst())
                        .font(.werk(size: 15, weight: .semibold))
                        .foregroundStyle(ThingsColor.textPrimary)
                }
                Text(summary(count: others.count, overlaps: overlaps))
                    .font(.werk(size: 11.5))
                    .foregroundStyle(ThingsColor.textSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            Rectangle().fill(ThingsColor.separator).frame(height: 1)
            GeometryReader { geometry in
                let gutter: CGFloat = 44
                let hourHeight = max(18, (geometry.size.height - 12) / CGFloat(hours.count))
                let y = { (date: Date) -> CGFloat in
                    CGFloat(date.timeIntervalSince(dayStart) / 3600 - Double(hours.lowerBound)) * hourHeight + 6
                }
                ZStack(alignment: .topLeading) {
                    ForEach(Array(hours), id: \.self) { hour in
                        Rectangle().fill(ThingsColor.separator.opacity(0.6)).frame(height: 1)
                            .offset(y: CGFloat(hour - hours.lowerBound) * hourHeight + 6)
                        Text(String(format: "%02d:00", hour))
                            .font(.werk(size: 10.5))
                            .monospacedDigit()
                            .foregroundStyle(ThingsColor.textTertiary)
                            .offset(x: 8, y: CGFloat(hour - hours.lowerBound) * hourHeight + 8)
                    }
                    ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                        let laneWidth = (geometry.size.width - gutter - 8) / CGFloat(slots[index].laneCount)
                        blockView(block)
                            .frame(width: max(10, laneWidth - 3), height: max(16, y(block.end) - y(block.start) - 2))
                            .offset(x: gutter + laneWidth * CGFloat(slots[index].lane), y: y(block.start) + 1)
                    }
                }
            }
        }
        .background(ThingsColor.backgroundContent)
    }

    @ViewBuilder private func blockView(_ block: Block) -> some View {
        if let event = block.event {
            EventBlock(event: event)
        } else {
            newBlock(block)
        }
    }

    /// De nieuwe afspraak, gestippeld; in Etiket als limoen vlak met inkt.
    private func newBlock(_ block: Block) -> some View {
        let etiket = ThemeStore.shared.look == .etiket
        let ink = etiket ? Etiket.ink : ThingsColor.textPrimary
        return VStack(alignment: .leading, spacing: 1) {
            Text(block.title)
                .font(.werk(size: 11.5, weight: .semibold))
                .lineLimit(1)
            Text(DutchDate.range(block.start, block.end))
                .font(.werk(size: 10.5))
                .monospacedDigit()
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(etiket ? Etiket.lime : ThingsColor.accent.opacity(0.35))
        .overlay(alignment: .leading) { Rectangle().fill(ink).frame(width: 3) }
        .overlay { Rectangle().strokeBorder(ink, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])) }
        .clipped()
    }

    /// Minstens 8 tot 18 uur, verder zo ruim als de afspraken van die dag.
    private func hourRange(_ blocks: [Block], dayStart: Date) -> ClosedRange<Int> {
        let starts = blocks.map { Int($0.start.timeIntervalSince(dayStart) / 3600) }
        let ends = blocks.map { Int(ceil($0.end.timeIntervalSince(dayStart) / 3600)) }
        let first = max(0, min(8, starts.min() ?? 8))
        let last = min(24, max(18, ends.max() ?? 18))
        return first...max(first + 1, last - 1)
    }

    private func summary(count: Int, overlaps: Int) -> String {
        let events = count == 1 ? "1 afspraak" : "\(count) afspraken"
        return overlaps == 0 ? events : "\(events) · \(overlaps) overlapt"
    }
}

/// Annuleren en Bewaren onder de editor. Etiket: kapitalen, rechthoekig, Bewaren als limoen vlak met inkt (zoals
/// het ontwerp "Afspraak maken"); de andere thema's houden de knoppen van de bladen.
struct EditorButtonStyle: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        if ThemeStore.shared.look == .etiket {
            configuration.label
                .textCase(.uppercase)
                .font(.werk(size: 12.5, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(primary ? Etiket.ink : ThingsColor.textPrimary)
                .padding(.horizontal, 18)
                .frame(height: 34)
                .background(Rectangle().fill(primary ? Etiket.lime : Color.clear))
                .overlay(Rectangle().strokeBorder(primary ? Color.clear : Etiket.edge))
                .opacity(configuration.isPressed ? 0.75 : 1)
                .contentShape(Rectangle())
        } else {
            SheetButtonStyle(kind: primary ? .primary : .plain).makeBody(configuration: configuration)
        }
    }
}

// MARK: - Losgehaalde afspraak

/// Wat er in de editor stond op het moment van loshalen.
struct EventCarry {
    var original: EventEdit?
    var draft: EventEdit?
    var isEditing: Bool
}

/// Een losgehaalde afspraak: een zwevend venster boven de app, zodat je ernaast verder kunt zoeken.
@MainActor
enum FloatingEvent {
    /// De open vensters (een NSPanel moet ergens vastgehouden worden).
    private static var panels: [NSPanel] = []

    static func open(target: EventTarget, carry: EventCarry, appState: AppState) -> NSPanel {
        let size = NSSize(width: 620, height: 780)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                            backing: .buffered, defer: false)
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 460, height: 480)
        let root = EventDetailView(target: target, carry: carry, floating: true) { [weak panel] in panel?.close() }
            .environment(appState)
            .modelContainer(Persistence.container)
        let host = NSHostingController(rootView: root)
        host.sizingOptions = []   // het venster houdt zijn eigen maat; de editor vult hem
        panel.contentViewController = host
        panel.setContentSize(size)
        panels.append(panel)
        var token: NSObjectProtocol?
        token = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: panel,
                                                       queue: .main) { _ in
            MainActor.assumeIsolated {
                panels.removeAll { $0 === panel }
                if let token { NotificationCenter.default.removeObserver(token) }
            }
        }
        panel.orderFront(nil)
        return panel
    }

    /// Zet het venster zo neer dat de muis bovenaan in het midden staat (waar de greep zat).
    static func move(_ panel: NSPanel, grabAt point: NSPoint) {
        panel.setFrameTopLeftPoint(NSPoint(x: point.x - panel.frame.width / 2, y: point.y + 18))
    }
}
