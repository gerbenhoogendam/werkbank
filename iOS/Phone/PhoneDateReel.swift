import SwiftUI

// Glas: datum en tijd kiezen met wielen die draaien als een trommel. Naar Date Reel van liquidglass.onemorethink.dev
// (MIT): de maten komen uit `DATE_REEL` in `glass-date-reel.tsx`. Het schuiven zelf (uitlopen na een veeg, landen op
// een regel, rekken voorbij het eind) is dat van iOS; de trommel is getekend per rij.

/// De maten van de trommel.
enum PhReel {
    /// Een rij (punten) en hoe ver hij de trommel draait (20°).
    static let row: CGFloat = 36
    static let angle = 20.0 * Double.pi / 180
    /// De straal van de trommel (3,36 rijen) en hoe ver het oog staat, in stralen (dat maakt een rij smaller als hij
    /// wegdraait).
    static let radius: CGFloat = 3.36 * row
    static let depth = 4.0
    /// Een rij vervaagt met cos(hoek)^1,5.
    static let fade = 1.5
    /// Rijen boven en onder de band waar het schuifvlak ruimte voor houdt: na 4,5 rij is een rij weggedraaid (90°).
    static let side = 4
    static var scroll: CGFloat { row * CGFloat(side * 2 + 1) }
    /// Wat er van de trommel te zien is.
    static var shown: CGFloat { 204 }
    /// Een wiel dat je loslaat of aantikt komt tot rust zonder door te veren (ω 17,5, ζ 1,04).
    static let settle = Animation.spring(response: 0.36, dampingFraction: 1)
    /// Een waarde van buitenaf draait de wielen op een zachtere veer (ω 12,75).
    static let set = Animation.spring(response: 0.49, dampingFraction: 1)
    /// De wielen komen na elkaar in beeld: zoveel seconden ertussen, en zoveel rijen draaien ze daarbij.
    static let stagger = 0.07
    static let intro = 6

    /// Eén rij op de trommel: waar hij staat, hoe plat en smal hij is en hoe zichtbaar.
    static func drum(_ content: EmptyVisualEffect, _ proxy: GeometryProxy) -> some VisualEffect {
        let box = proxy.bounds(of: .scrollView(axis: .vertical)) ?? .zero
        // Hoe ver het midden van de rij van het midden van het wiel af ligt.
        let distance = proxy.size.height / 2 - box.midY
        let turn = min(max(Double(distance / row) * angle, -Double.pi / 2), Double.pi / 2)
        let facing = max(cos(turn), 0)
        return content
            .scaleEffect(x: depth / (depth + 1 - facing), y: facing)
            .offset(y: radius * sin(turn) - distance)
            .opacity(pow(facing, fade))
    }
}

/// Eén wiel: de namen onder elkaar op een trommel; de rij in de band is de keuze.
struct PhReelWheel: View {
    let labels: [String]
    @Binding var index: Int
    /// Gaat het wiel rond (maand, dag, uur, minuut) of houdt het op (jaar).
    var cyclic = true
    var width: CGFloat
    /// Het hoeveelste wiel dit is: zoveel later komt het in beeld.
    var order = 0
    var name = ""
    /// Waar de tekst in het wiel staat: een breed wiel (overal te slepen) houdt zo zijn cijfers bij de buren.
    var align: Alignment = .center

    @State private var position: Int?
    @State private var arrived = false
    /// Na het indraaien: pas dan telt waar het wiel stilstaat als keuze.
    @State private var ready = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var count: Int { max(labels.count, 1) }
    /// Een rond wiel is de lijst vaak achter elkaar; je begint in het midden.
    private var repeats: Int { cyclic ? 80 : 1 }
    private var home: Int { cyclic ? count * (repeats / 2) : 0 }

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(0..<(count * repeats), id: \.self) { id in
                    Text(labels.isEmpty ? "" : labels[id % count])
                        .font(.geist(20, id == position ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(Ph.ink)
                        .lineLimit(1)
                        .padding(.horizontal, align == .center ? 0 : 6)
                        .frame(width: width, height: PhReel.row, alignment: align)
                        .contentShape(Rectangle())
                        // Een rij boven of onder de band aantikken draait hem erin.
                        .onTapGesture { withAnimation(PhReel.settle) { position = id } }
                        .visualEffect { content, proxy in PhReel.drum(content, proxy) }
                }
            }
            .scrollTargetLayout()
        }
        .scrollPosition(id: $position, anchor: .center)
        .scrollTargetBehavior(.viewAligned)
        .contentMargins(.vertical, (PhReel.scroll - PhReel.row) / 2, for: .scrollContent)
        .scrollIndicators(.never)
        .frame(width: width, height: PhReel.scroll)
        .opacity(arrived ? 1 : 0)
        .sensoryFeedback(.selection, trigger: position) { _, _ in ready }
        .onScrollPhaseChange { _, phase in
            if phase == .idle { commit() }
        }
        .onAppear(perform: arrive)
        .onChange(of: index) { _, value in turn(to: value) }
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityValue(labels.indices.contains(index) ? labels[index] : "")
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 1 : -1
            let next = cyclic ? ((index + step) % count + count) % count : min(max(index + step, 0), count - 1)
            index = next
        }
    }

    /// Het wiel komt in beeld terwijl het een paar rijen naar zijn waarde draait, na de wielen links ervan.
    private func arrive() {
        let target = home + min(max(index, 0), count - 1)
        guard !reduceMotion else {
            position = target
            arrived = true
            ready = true
            return
        }
        position = cyclic ? target - (PhReel.intro + order) : max(target - (PhReel.intro + order), 0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03 + PhReel.stagger * Double(order)) {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.36)) { arrived = true }
            withAnimation(PhReel.set) {
                position = target
            } completion: {
                ready = true
            }
        }
    }

    /// De rij waarop het wiel stilstaat wordt de keuze.
    private func commit() {
        guard ready, let position else { return }
        let landed = cyclic ? ((position % count) + count) % count : min(max(position, 0), count - 1)
        if landed != index { index = landed }
    }

    /// Een waarde van buitenaf (een andere regel, een dag die niet bestaat): het wiel draait er langs de korte kant heen.
    private func turn(to value: Int) {
        guard ready else { return }
        let current = position ?? home
        let shown = cyclic ? ((current % count) + count) % count : current
        guard shown != value else { return }
        var target = current - shown + value
        if cyclic {
            if target - current > count / 2 { target -= count } else if current - target > count / 2 { target += count }
        }
        withAnimation(PhReel.set) { position = target }
    }
}

/// De wielen voor een datum (dag, maand, jaar) of een tijd (uur, minuut), met de band eroverheen.
struct PhDateReel: View {
    enum Mode { case date, time }

    @Binding var selection: Date
    let mode: Mode

    /// De stap van de minuten: vijf, tenzij de tijd al tussen twee vijven in ligt.
    @State private var step: Int
    private let calendar = Calendar.current
    private let years: [Int]

    init(selection: Binding<Date>, mode: Mode) {
        _selection = selection
        self.mode = mode
        let calendar = Calendar.current
        _step = State(initialValue: calendar.component(.minute, from: selection.wrappedValue) % 5 == 0 ? 5 : 1)
        let now = calendar.component(.year, from: .now)
        let year = calendar.component(.year, from: selection.wrappedValue)
        years = Array(min(year, now - 3)...max(year, now + 7))
    }

    private static let months: [String] = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "nl_NL")
        return (formatter.shortMonthSymbols ?? []).map { $0.replacingOccurrences(of: ".", with: "") }
    }()

    var body: some View {
        HStack(spacing: 4) {
            switch mode {
            case .date:
                PhReelWheel(labels: (1...31).map(String.init), index: part(.day, offset: -1), width: 104, order: 0,
                            name: "Dag", align: .trailing)
                PhReelWheel(labels: Self.months, index: part(.month, offset: -1), width: 64, order: 1, name: "Maand")
                PhReelWheel(labels: years.map(String.init), index: yearIndex, cyclic: false, width: 112, order: 2,
                            name: "Jaar", align: .leading)
            case .time:
                PhReelWheel(labels: (0..<24).map { String(format: "%02d", $0) }, index: part(.hour, offset: 0),
                            width: 146, order: 0, name: "Uur", align: .trailing)
                PhReelWheel(labels: stride(from: 0, to: 60, by: step).map { String(format: "%02d", $0) },
                            index: minuteIndex, width: 146, order: 1, name: "Minuut", align: .leading)
            }
        }
        .phReelBand()
        // Een wiel draai je zonder toetsenbord; dat zou het wiel afdekken.
        .onAppear {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
    }

    // MARK: Waarden

    private func part(_ component: Calendar.Component, offset: Int) -> Binding<Int> {
        Binding(get: { calendar.component(component, from: selection) + offset },
                set: { change(component, to: $0 - offset) })
    }

    private var yearIndex: Binding<Int> {
        Binding(get: { max((years.firstIndex(of: calendar.component(.year, from: selection)) ?? 0), 0) },
                set: { if years.indices.contains($0) { change(.year, to: years[$0]) } })
    }

    private var minuteIndex: Binding<Int> {
        Binding(get: { calendar.component(.minute, from: selection) / step },
                set: { change(.minute, to: $0 * step) })
    }

    /// Eén deel van de datum anders; een dag die in die maand niet bestaat wordt de laatste dag (het wiel draait terug).
    private func change(_ component: Calendar.Component, to value: Int) {
        var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: selection)
        parts.setValue(value, for: component)
        if let year = parts.year, let month = parts.month,
           let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
           let days = calendar.range(of: .day, in: .month, for: first)?.count {
            parts.day = min(parts.day ?? 1, days)
        }
        if let date = calendar.date(from: parts), date != selection { selection = date }
    }
}

/// Een veldregel met een datum of tijd. De waarde staat als pil naast de naam; tikken zet de wielen eronder.
struct PhReelRow: View {
    let label: String
    @Binding var selection: Date
    let mode: PhDateReel.Mode
    /// Welke regel open staat (één tegelijk).
    @Binding var open: String?

    private var isOpen: Bool { open == label }

    private static let day: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "nl_NL")
        formatter.dateFormat = "EEE d MMM yyyy"
        return formatter
    }()

    private static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "nl_NL")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private var text: String {
        switch mode {
        case .date: Self.day.string(from: selection).replacingOccurrences(of: ".", with: "")
        case .time: Self.time.string(from: selection)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                PhFieldLabel(text: label).phNameColumn()
                Button {
                    withAnimation(PhMotion.open) { open = isOpen ? nil : label }
                } label: {
                    Text(text)
                        .font(Ph.text(16, isOpen ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(isOpen ? Ph.lime : Ph.ink)
                        .contentTransition(.numericText())
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(Capsule().fill(isOpen ? Ph.lime.opacity(0.14) : Ph.pill))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(label): \(text)")
                .accessibilityAddTraits(isOpen ? .isSelected : [])
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .frame(minHeight: PhSize.row)
            if isOpen {
                PhDateReel(selection: $selection, mode: mode)
                    .padding(.bottom, 8)
                    .transition(.opacity)
            }
        }
        .phRowLine()
        .animation(.easeOut(duration: 0.2), value: text)
    }
}

extension View {
    /// De omlijsting van een of meer wielen: de band in het midden en de trommel die boven en onder zacht wegloopt.
    func phReelBand() -> some View {
        frame(maxWidth: .infinity)
            .frame(height: PhReel.shown)
            // De band over de wielen is een egaal vlak, geen glas.
            .background {
                Capsule().fill(Ph.ink.opacity(Ph.isDark ? 0.12 : 0.06))
                    .frame(height: PhReel.row)
                    .padding(.horizontal, 14)
            }
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.16),
                                         .init(color: .black, location: 0.84), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .clipped()
            // Het schuifvlak is hoger dan wat je ziet: zonder dit vangt het ook tikken op de regel erboven.
            .contentShape(Rectangle())
    }
}

/// Begin en einde op één regel: twee even brede pillen met een pijl ertussen; een tik opent het wiel van die tijd
/// eronder (één tegelijk). Overal waar een tijdvak gekozen wordt.
struct PhTimeSpan: View {
    @Binding var begin: Date
    @Binding var end: Date
    /// Welk wiel open staat ("Van" of "Tot").
    @Binding var open: String?
    /// Een afspraak kan de hele dag duren: dan staat er een vinkje achter de tijden en doen die niet mee.
    var allDay: Binding<Bool>? = nil

    private static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "nl_NL")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                chip("Van", date: begin)
                Image(systemName: "arrow.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Ph.ink3)
                    .accessibilityHidden(true)
                chip("Tot", date: end)
                if let allDay {
                    Button {
                        withAnimation(PhMotion.press) {
                            allDay.wrappedValue.toggle()
                            if allDay.wrappedValue { open = nil }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text("Dag").font(Ph.text(PhSize.label)).foregroundStyle(Ph.ink2)
                            PhCheck(isOn: allDay.wrappedValue, size: 26)
                        }
                        .padding(.leading, 8)
                        .padding(.trailing, 9)
                        .frame(height: 44)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Hele dag")
                    .accessibilityAddTraits(allDay.wrappedValue ? .isSelected : [])
                }
            }
            .padding(6)
            if open == "Van" {
                PhDateReel(selection: $begin, mode: .time).padding(.bottom, 8).transition(.opacity)
            } else if open == "Tot" {
                PhDateReel(selection: $end, mode: .time).padding(.bottom, 8).transition(.opacity)
            }
        }
    }

    private func chip(_ label: String, date: Date) -> some View {
        let isOpen = open == label
        let text = Self.time.string(from: date)
        let off = allDay?.wrappedValue ?? false
        return Button {
            withAnimation(PhMotion.open) { open = isOpen ? nil : label }
        } label: {
            HStack(spacing: 8) {
                Text(label).font(Ph.text(PhSize.label)).foregroundStyle(Ph.ink2)
                Text(text)
                    .font(Ph.text(16, isOpen ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isOpen ? Ph.lime : Ph.ink)
                    .contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(Capsule().fill(isOpen ? Ph.lime.opacity(0.14) : Ph.pill))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(off)
        .opacity(off ? 0.4 : 1)
        .accessibilityLabel("\(label): \(text)")
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}
