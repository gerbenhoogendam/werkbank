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
        label
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .onChange(of: focused) { _, now in onFocus(now) }
            .onKeyPress(.return) { action(); return .handled }
            .onKeyPress(.space) { action(); return .handled }
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: min(6, MailModeMetrics.radius) + 2, style: .continuous)
                        .strokeBorder(ThingsColor.textPrimary, lineWidth: 2)
                        .padding(-3)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { action() }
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

/// Datum of tijd als tekstveld met pijltjes (AppKit), met een melding als het de focus krijgt of kwijtraakt.
/// Tijd: de pijltjes zijn eerst de uren, Tab gaat naar de minuten; daar gaan pijltjes en stepper per kwartier
/// (naar het volgende of vorige hele kwartier); getypte minuten blijven zoals getypt.
struct StepDatePicker: NSViewRepresentable {
    @Binding var date: Date
    var elements: NSDatePicker.ElementFlags = .hourMinute
    /// Bij openen meteen in dit veld staan.
    var focusOnAppear = false
    var onFocus: (Bool) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> FocusPicker {
        let picker = FocusPicker()
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = elements
        picker.isBezeled = false
        picker.isBordered = false
        picker.drawsBackground = false
        picker.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        picker.dateValue = date
        picker.target = context.coordinator
        picker.action = #selector(Coordinator.changed(_:))
        picker.onFocus = { focused in DispatchQueue.main.async { context.coordinator.parent.onFocus(focused) } }
        if focusOnAppear {
            DispatchQueue.main.async { picker.window?.makeFirstResponder(picker) }
        }
        return picker
    }

    func updateNSView(_ picker: FocusPicker, context: Context) {
        context.coordinator.parent = self
        if picker.datePickerElements != elements { picker.datePickerElements = elements }
        if picker.dateValue != date { picker.dateValue = date }
    }

    final class FocusPicker: NSDatePicker {
        var onFocus: ((Bool) -> Void)?
        /// Welk deel (dag, maand, jaar of uur, minuut) de cursor heeft. NSDatePicker zegt dat niet, en tabt in
        /// SwiftUI niet uit het laatste deel weg; daarom houden we het zelf bij en geven de Tab dan door.
        private var field = 0
        private var fieldCount: Int { datePickerElements.contains(.yearMonthDay) ? 3 : 2 }

        override func becomeFirstResponder() -> Bool {
            let became = super.becomeFirstResponder()
            if became {
                let backwards = NSApp.currentEvent.map { $0.type == .keyDown && $0.modifierFlags.contains(.shift) } ?? false
                field = backwards ? fieldCount - 1 : 0
                onFocus?(true)
            }
            return became
        }

        override func keyDown(with event: NSEvent) {
            guard event.keyCode == 48 else { return super.keyDown(with: event) }
            let backwards = event.modifierFlags.contains(.shift)
            let next = field + (backwards ? -1 : 1)
            guard next < 0 || next >= fieldCount else {
                field = next
                return super.keyDown(with: event)
            }
            // Uit het laatste (of eerste) deel: SwiftUI kiest het volgende veld.
            nextResponder?.keyDown(with: event)
        }

        override func mouseDown(with event: NSEvent) {
            // shortcut: het deel schatten we uit de klikplek (dag/maand ~ een kwart, uur ~ de helft); goed genoeg.
            let x = convert(event.locationInWindow, from: nil).x / max(bounds.width, 1)
            field = fieldCount == 3 ? (x < 0.25 ? 0 : x < 0.45 ? 1 : 2) : (x < 0.45 ? 0 : 1)
            super.mouseDown(with: event)
        }

        override func resignFirstResponder() -> Bool {
            let resigned = super.resignFirstResponder()
            if resigned { onFocus?(false) }
            return resigned
        }
    }

    final class Coordinator: NSObject {
        var parent: StepDatePicker
        init(_ parent: StepDatePicker) { self.parent = parent }

        @MainActor @objc func changed(_ picker: NSDatePicker) {
            let old = parent.date
            var new = picker.dateValue
            if !parent.elements.contains(.yearMonthDay),
               let step = Self.minuteStep(from: old, to: new, event: NSApp.currentEvent) {
                new = Self.quarter(from: old, up: step > 0)
                picker.dateValue = new
            }
            parent.date = new
        }

        /// +1 of -1 als alleen de minuten één stap verschoven zijn door een pijltje of de stepper (niet door typen).
        static func minuteStep(from old: Date, to new: Date, event: NSEvent?) -> Int? {
            if let event, event.type == .keyDown, event.keyCode != 125, event.keyCode != 126 { return nil }
            let calendar = Calendar.current
            let a = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: old)
            let b = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: new)
            guard a.year == b.year, a.month == b.month, a.day == b.day, a.hour == b.hour,
                  let m0 = a.minute, let m1 = b.minute else { return nil }
            return QuarterStep.direction(oldMinute: m0, newMinute: m1)
        }

        /// Het volgende of vorige hele kwartier (over het uur heen), op hele minuten.
        static func quarter(from date: Date, up: Bool) -> Date {
            let minute = Calendar.current.component(.minute, from: date)
            let base = (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60
            return Date(timeIntervalSinceReferenceDate: base + Double(QuarterStep.delta(fromMinute: minute, up: up) * 60))
        }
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
