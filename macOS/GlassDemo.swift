import SwiftUI

// Demo "Werkbank" en "Opstellen" in het glasconcept: het ontwerp van het canvas "Glas en diepte" als SwiftUI,
// alleen de weergave (hover, indrukken, selecteren); geen functies, verzonnen gegevens.

/// De kleuren van het canvas (glas.css), licht en donker.
private struct Z {
    let dark: Bool
    var bg: Color { dark ? Color(glassHex: 0x08090A) : Color(glassHex: 0xFBFBFC) }
    var stage: Color { dark ? Color(glassHex: 0x121315) : Color(glassHex: 0xECECEE) }
    var stageRGB: SIMD3<Double> { dark ? GlassPalette.rgb(0x121315) : GlassPalette.rgb(0xECECEE) }
    var surface: Color { dark ? Color(glassHex: 0x0D0E10) : .white }
    var surfaceRGB: SIMD3<Double> { dark ? GlassPalette.rgb(0x0D0E10) : SIMD3(1, 1, 1) }
    var muted: Color { dark ? Color(glassHex: 0x131416) : Color(glassHex: 0xF3F3F5) }
    var ink: Color { dark ? Color(glassHex: 0xF4F4F5) : Color(glassHex: 0x0B0B0C) }
    var ink2: Color { dark ? Color(glassHex: 0x8E8F98) : Color(glassHex: 0x66666E) }
    var ink3: Color { dark ? Color(glassHex: 0x7C7D85) : Color(glassHex: 0x6E6E75) }
    var line: Color { dark ? .white.opacity(0.075) : .black.opacity(0.08) }
    var grid: Color { dark ? .white.opacity(0.065) : .black.opacity(0.065) }
    var blue: Color { dark ? Color(glassHex: 0x3291FF) : Color(glassHex: 0x0A6CFF) }
    var shadow: Color { dark ? .black.opacity(0.4) : .black.opacity(0.06) }
    static let orange = Color(glassHex: 0xFF6801)
    static let orangeRGB = GlassPalette.rgb(0xFF6801)
    var purple: Color { dark ? Color(glassHex: 0xB48CFF) : Color(glassHex: 0x8D48E8) }
    var klant: Color { dark ? Color(glassHex: 0xFF8A3D) : Color(glassHex: 0xE25E00) }
}

private extension Font {
    /// SF Pro, zoals het canvas.
    static func sf(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }
}

private struct ZKey: EnvironmentKey { static let defaultValue = Z(dark: false) }
private extension EnvironmentValues {
    var z: Z { get { self[ZKey.self] } set { self[ZKey.self] = newValue } }
}

/// Het vervagende raster van het canvas: cellen van 28 pt, haarlijnen, naar buiten weg.
private struct HairGrid: View {
    var color: Color
    var body: some View {
        Canvas { ctx, size in
            let cell = 28.0, line = 0.5
            var p = Path()
            var x = (size.width / 2).truncatingRemainder(dividingBy: cell)
            while x < size.width { p.addRect(CGRect(x: x, y: 0, width: line, height: size.height)); x += cell }
            var y = (size.height / 2).truncatingRemainder(dividingBy: cell)
            while y < size.height { p.addRect(CGRect(x: 0, y: y, width: size.width, height: line)); y += cell }
            ctx.fill(p, with: .color(color))
        }
        .mask(EllipticalGradient(stops: [.init(color: .black, location: 0.35), .init(color: .clear, location: 1)],
                                 center: .center, startRadiusFraction: 0, endRadiusFraction: 0.8))
        .allowsHitTesting(false)
    }
}

/// Een paneel: het vlak (`--stage`), hoeken 20, glas erop mogelijk.
private struct Panel<Content: View>: View {
    var grid = false
    @ViewBuilder var content: Content
    @Environment(\.z) private var z
    var body: some View {
        GlassStage(grid: false, surface: z.stageRGB) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background { if grid { HairGrid(color: z.grid) } }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// Een rond glazen knopje met een icoon (geen tekst), bijvoorbeeld de play van een kaart.
private struct GlassDot<Icon: View>: View {
    var size: CGFloat
    var material: GlassLook.Material = .clear(tint: 0.6)
    @ViewBuilder var icon: Icon
    var body: some View {
        GlassHost(material: material, height: size, width: size, action: {}) { _ in icon }
    }
}

// MARK: Werkbank

struct GlassDemoWerkbankPage: View {
    // (Testen: `-glasEdit "<titel>"` opent die afspraak in het bewerkvenster.)
    @State private var editing = DemoBoard.events.first { $0.title == UserDefaults.standard.string(forKey: "glasEdit") }
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let z = Z(dark: scheme == .dark)
        GeometryReader { g in
            VStack(spacing: 20) {
                HStack(alignment: .top, spacing: 20) {
                    ForEach(DemoBoard.columns, id: \.name) { col in ColumnPanel(column: col) }
                }
                .frame(height: max(200, (g.size.height - 20) * 0.38))
                HStack(alignment: .top, spacing: 20) {
                    WeekPanel(editing: $editing).frame(maxWidth: .infinity)
                    TijdSchrijvenPanel().frame(width: min(440, g.size.width * 0.32))
                }
                .frame(maxHeight: .infinity)
            }
        }
        .overlay {
            if let e = editing {
                ZStack {
                    Color.black.opacity(z.dark ? 0.4 : 0.16).ignoresSafeArea()
                        .onTapGesture { editing = nil }
                    EventEditor(event: e) { editing = nil }
                        .transition(.scale(scale: 0.97).combined(with: .opacity))
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.14), value: editing?.id)
        .environment(\.z, z)
        .font(.sf(13))
        .foregroundStyle(z.ink)
    }
}

private enum DemoBoard {
    struct Card { let title: String; var tag: String? = nil; var mail = false; var running = false }
    struct Column { let name: String; let cards: [Card] }
    static let columns: [Column] = [
        .init(name: "Inbox", cards: [.init(title: "Wachtwoordbeleid Helpdesk Noord", mail: true), .init(title: "Printer tweede verdieping", mail: true)]),
        .init(name: "Te doen", cards: [.init(title: "Kassa Bakkerij Zon vervangen", tag: "Bakkerij Zon"), .init(title: "Offerte werkplekken versturen"),
                                       .init(title: "Backup NAS-02 nakijken")]),
        .init(name: "Bezig", cards: [.init(title: "Laptop Jan Vos ophalen", running: true)]),
        .init(name: "Wacht op klant", cards: [.init(title: "Licentie Studio Licht verlengen")]),
    ]

    enum Kind { case werk, prive, klant }
    struct Event: Identifiable { let id = UUID(); let day: Int; let start: Double; let end: Double; let title: String; let kind: Kind; var half: Int? = nil; var place: String? = nil }
    static let dayNames = ["maandag 7 december", "dinsdag 8 december", "woensdag 9 december", "donderdag 10 december", "vrijdag 11 december"]
    static func calendar(_ k: Kind) -> String { switch k { case .werk: "Werk"; case .prive: "Privé"; case .klant: "Klanten" } }
    static let events: [Event] = (0..<5).map { Event(day: $0, start: 8, end: 9, title: "GH Stand-up", kind: .werk, place: "Online") } + [
        .init(day: 0, start: 10, end: 12, title: "Migratie Lotte", kind: .klant, place: "Kerkstraat 4, Voorbeeld"),
        .init(day: 1, start: 9.5, end: 11, title: "Bakkerij Zon: kassa", kind: .klant, place: "Dorpsstraat 12, Voorbeeld"),
        .init(day: 2, start: 11, end: 12.5, title: "Studio Licht", kind: .klant, place: "Havenweg 8, Voorbeeld"),
        .init(day: 3, start: 9.5, end: 10.5, title: "Kassa testen", kind: .werk, half: 0),
        .init(day: 3, start: 9.5, end: 11, title: "Belronde", kind: .werk, half: 1),
        .init(day: 3, start: 11.5, end: 12.5, title: "GH Overleg Hoveniers", kind: .werk),
        .init(day: 1, start: 13, end: 14, title: "Lunch met Robin", kind: .prive, place: "Café De Brug"),
        .init(day: 3, start: 14.5, end: 16, title: "Laptop Jan Vos instellen", kind: .werk, place: "Kantoor"),
        .init(day: 4, start: 16, end: 16.75, title: "GH Weekafsluiting", kind: .werk),
    ]

    struct Entry { let logo: String?; let who: String; let when: String; let what: String; let hours: String }
    static let entries: [Entry] = [
        .init(logo: "J", who: "Jan Vos", when: "zo 13 dec 11:00", what: "Laptop ingesteld", hours: "1,25"),
        .init(logo: "S", who: "Studio Licht", when: "zo 13 dec 09:00", what: "Mailbox opgeschoond", hours: "0,75"),
        .init(logo: nil, who: "Intern", when: "za 12 dec 14:00", what: "Belronde", hours: "0,75"),
        .init(logo: "H", who: "Helpdesk Noord", when: "za 12 dec 10:00", what: "Wachtwoordbeleid", hours: "1,25"),
    ]

    /// 60 dagen vanaf vandaag (do 10 dec): aantal afspraken, of nil voor het weekend.
    static let days: [(label: String, count: Int?)] = {
        let names = ["ma", "di", "wo", "do", "vr", "za", "zo"], months = ["dec", "jan", "feb"]
        var seed: UInt64 = 7
        func next() -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) }
        return (0..<60).map { i in
            let wd = (3 + i) % 7
            var d = 10 + i, m = 0
            if d > 31 { d -= 31; m = 1 }
            if m == 1 && d > 31 { d -= 31; m = 2 }
            let label = "\(names[wd]) \(d) \(months[m])"
            if wd >= 5 { return (label, nil) }
            let quiet = (m == 0 && d >= 24) || (m == 1 && d == 1)
            let pool = i < 21 ? [0, 1, 2, 3, 3, 4, 5, 6, 7] : [0, 1, 1, 2, 2, 3, 4]
            return (label, i == 0 ? 7 : quiet ? 0 : pool[next() % pool.count])
        }
    }()
}

private struct ColumnPanel: View {
    var column: DemoBoard.Column
    @State private var selected: String?
    @Environment(\.z) private var z

    var body: some View {
        Panel(grid: true) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(column.name).font(.sf(30, .semibold)).tracking(-0.75)
                    Text("\(column.cards.count)").font(.sf(11)).foregroundStyle(Z.orange)
                }
                .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 8)
                VStack(spacing: 12) {
                    ForEach(column.cards, id: \.title) { card in
                        DemoCardView(card: card, selected: selected == card.title) { selected = selected == card.title ? nil : card.title }
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8)
            }
        }
    }
}

private struct DemoCardView: View {
    var card: DemoBoard.Card
    var selected: Bool
    var tap: () -> Void
    @State private var hover = false
    @State private var done = false
    @Environment(\.z) private var z

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                if card.mail { Circle().fill(z.blue).frame(width: 6, height: 6) }
                Marquee(text: card.title, running: hover, font: .sf(14, .semibold), onlyIfLong: true)
                    .strikethrough(done).opacity(done ? 0.45 : 1)
                HStack(spacing: 6) {
                    if card.running {
                        GlassDot(size: 18, material: .tinted(Z.orangeRGB)) {
                            Image(systemName: "waveform").font(.sf(8, .bold)).foregroundStyle(.white)
                        }
                    } else {
                        GlassDot(size: 18) { GlassIconView(icon: .play, size: 11).foregroundStyle(z.blue) }
                    }
                    GlassCheckbox(isOn: $done, box: 12, circle: true, subtle: true)
                }
                .glassSurface(z.surfaceRGB)
                .padding(.leading, 4)
            }
            if let tag = card.tag {
                Text(tag).font(.sf(11, .medium)).foregroundStyle(z.ink2).padding(.horizontal, 7).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4).fill(z.dark ? .white.opacity(0.08) : .black.opacity(0.05)))
            }
            if card.running {
                HStack(spacing: 6) {
                    Image(systemName: "clock").font(.sf(11, .medium))
                    Text("Loopt 0:42").font(.system(size: 12, weight: .medium, design: .monospaced))
                }
                .foregroundStyle(Z.orange)
            }
        }
        .padding(.leading, 16).padding(.trailing, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 11, style: .continuous).fill(z.surface)
                .shadow(color: card.running ? Z.orange.opacity(0.18) : z.shadow, radius: card.running ? 9 : hover ? 8 : 4, y: card.running ? 6 : hover ? 5 : 2)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(selected ? z.blue : card.running ? Z.orange : z.line, lineWidth: selected || card.running ? 1.5 : 1)
        }
        .scaleEffect(hover ? 1.01 : 1)
        .offset(y: hover ? -1 : 0)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hover)
        .animation(.easeOut(duration: 0.15), value: selected)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(perform: tap)
    }
}

// MARK: Agenda

private struct WeekPanel: View {
    @Binding var editing: DemoBoard.Event?
    @State private var hovered: UUID?
    @State private var shown: Int?
    private let h0 = 8.0, hours = 9
    @Environment(\.z) private var z

    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 0) {
                head
                days
                grid.padding(.horizontal, 20).padding(.bottom, 8)
                Timeline().padding(.leading, 64).padding(.trailing, 20).padding(.bottom, 16)
            }
        }
    }

    private var head: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Text("Week 50").font(.sf(17, .semibold))
                    Text("7 dec – 11 dec").font(.sf(13)).foregroundStyle(z.ink2)
                    GlassButton(size: .sm, action: {}) { Text("Vandaag").font(.sf(13, .semibold)) }
                        .scaleEffect(30.0 / 32.0)
                }
                HStack(spacing: 10) { Wheel(vertical: false); Wheel(vertical: true) }.padding(.leading, -4)
            }
            Spacer()
            ForEach([("Werk", z.blue), ("Privé", z.purple), ("Klanten", Z.orange)], id: \.0) { name, color in
                HStack(spacing: 5) { Circle().fill(color).frame(width: 8, height: 8); Text(name).font(.sf(12.5, .medium)).foregroundStyle(z.ink2) }
            }
            HoverIcon(system: "arrow.up.left.and.arrow.down.right")
        }
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 12)
    }

    private var days: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: 44, height: 1)
            ForEach(Array(["ma", "di", "wo", "do", "vr"].enumerated()), id: \.offset) { i, name in
                HStack(spacing: 6) {
                    Text(name).font(.sf(12)).foregroundStyle(z.ink2)
                    if i == 3 {
                        Text("10").font(.sf(15, .medium)).foregroundStyle(.white).padding(.horizontal, 6).frame(minWidth: 24, minHeight: 24)
                            .background(Capsule().fill(Z.orange))
                    } else {
                        Text("\(7 + i)").font(.sf(15, .medium))
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(z.line).frame(height: 1) }
    }

    private var grid: some View {
        GeometryReader { g in
            let colw = (g.size.width - 44) / 5
            let hh = g.size.height / Double(hours)
            ZStack(alignment: .topLeading) {
                ForEach(0..<hours, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 0) {
                        Rectangle().fill(z.line).frame(height: 1)
                        Text(String(format: "%02d:00", Int(h0) + i)).font(.sf(10.5)).foregroundStyle(z.ink3).monospacedDigit().padding(.leading, 2).padding(.top, 2)
                    }
                    .offset(y: Double(i) * hh)
                }
                ForEach(DemoBoard.events) { e in
                    let w = e.half == nil ? colw - 4 : (colw - 6) / 2
                    let x = 44 + Double(e.day) * colw + 2 + Double(e.half ?? 0) * (w + 2)
                    EventView(event: e, selected: editing?.id == e.id, onHover: { hovered = $0 ? e.id : (hovered == e.id ? nil : hovered) }) { editing = e }
                        .frame(width: w, height: (e.end - e.start) * hh - 3)
                        .offset(x: x, y: (e.start - h0) * hh + 1)
                        // De afspraak onder de muis (met zijn popover) boven de rest.
                        .zIndex(hovered == e.id || UserDefaults.standard.string(forKey: "glasHover") == e.title ? 1 : 0)
                }
                Rectangle().fill(Z.orange).frame(width: colw, height: 1.5).offset(x: 44 + 3 * colw, y: (13.6 - h0) * hh)
                Circle().fill(Z.orange).frame(width: 6, height: 6).offset(x: 44 + 3 * colw - 3, y: (13.6 - h0) * hh - 2.25)
            }
        }
        .frame(maxHeight: .infinity)
    }
}

/// Een minimalistisch wieltje: zeven streepjes, licht, naar buiten vervagend; bij hover het accent.
private struct Wheel: View {
    var vertical: Bool
    @State private var hover = false
    @Environment(\.z) private var z
    var body: some View {
        let layout = vertical ? AnyLayout(HStackLayout(spacing: 3.5)) : AnyLayout(VStackLayout(spacing: 3.5))
        layout {
            ForEach(0..<7, id: \.self) { i in
                Capsule().fill(hover ? Z.orange : z.ink3)
                    .frame(width: vertical ? 1 : 18, height: vertical ? 18 : 1)
                    .opacity([0.08, 0.2, 0.42, 0.75, 0.42, 0.2, 0.08][i])
            }
        }
        .frame(width: vertical ? 33 : 24, height: vertical ? 24 : 30)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
        .help(vertical ? "Inzoomen in tijd" : "Door de dagen")
    }
}

private struct HoverIcon: View {
    var system: String
    var size: CGFloat = 13
    @State private var hover = false
    @Environment(\.z) private var z
    var body: some View {
        Image(systemName: system).font(.sf(size, .medium)).foregroundStyle(hover ? z.ink : z.ink2)
            .frame(width: 28, height: 28)
            .background(Circle().fill(hover ? z.line : .clear))
            .contentShape(Circle())
            .onHover { hover = $0 }
            .animation(.easeOut(duration: 0.12), value: hover)
    }
}

/// Een afspraak naar de GlassCard van de site; bij hover loopt de titel door zoals de GlassBadge.
private struct EventView: View {
    var event: DemoBoard.Event
    var selected: Bool
    var onHover: (Bool) -> Void = { _ in }
    var tap: () -> Void
    @State private var hover = false
    /// De popover komt pas na een halve seconde stilstaan op de afspraak.
    @State private var showPop = false
    @Environment(\.z) private var z

    var body: some View {
        let one = event.end - event.start <= 1
        let kindColor: Color = switch event.kind { case .werk: z.blue; case .prive: z.purple; case .klant: z.klant }
        let labColor = selected ? .white.opacity(0.85) : kindColor
        let time = one ? hm(event.start) : "\(hm(event.start))–\(hm(event.end))"
        Group {
            if one {
                HStack(spacing: 5) {
                    Text(time).font(.sf(9.5, .semibold)).tracking(0.5).foregroundStyle(labColor).monospacedDigit().fixedSize()
                    Marquee(text: event.title, running: false, font: .sf(12, .semibold))
                }
                .frame(maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(time).font(.sf(9.5, .semibold)).tracking(0.5).foregroundStyle(labColor).monospacedDigit().lineLimit(1)
                    Marquee(text: event.title, running: false, font: .sf(12, .semibold))
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, one ? 0 : 6)
        .foregroundStyle(selected ? .white : (z.dark ? .white : Color(glassHex: 0x171717)))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected ? z.blue : (z.dark ? Color(white: 0.16).opacity(0.62) : .white.opacity(0.85)))
                .shadow(color: selected ? z.blue.opacity(0.35) : .black.opacity(z.dark ? 0.3 : 0.08), radius: hover ? 10 : 7, y: hover ? 6 : 4)
        }
        .overlay { if z.dark && !selected { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.45), lineWidth: 0.95) } }
        .scaleEffect(hover ? 1.02 : 1)
        .overlay(alignment: popAlignment) {
            // (Testen: `-glasHover "<titel>"` laat de popover van die afspraak staan.)
            if (showPop || UserDefaults.standard.string(forKey: "glasHover") == event.title) && !selected {
                EventPopover(event: event)
                    .alignmentGuide(.leading) { event.day >= 3 ? $0[.trailing] + 10 : $0[.leading] }
                    .alignmentGuide(.trailing) { event.day >= 3 ? $0[.trailing] : $0[.leading] - 10 }
                    .transition(.scale(scale: 0.96, anchor: event.day >= 3 ? .trailing : .leading).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.12), value: showPop)
        .animation(.easeOut(duration: 0.12), value: hover)
        .zIndex(hover ? 1 : 0)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hover)
        .animation(.easeOut(duration: 0.15), value: selected)
        .contentShape(Rectangle())
        .onHover { inside in
            hover = inside
            onHover(inside)
            if !inside { showPop = false }
        }
        .task(id: hover) {
            guard hover else { return }
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled && hover { showPop = true }
        }
        .onTapGesture(perform: tap)
    }

    private func hm(_ h: Double) -> String { String(format: "%02d:%02d", Int(h), Int((h.truncatingRemainder(dividingBy: 1) * 60).rounded())) }

    /// Naast de afspraak: rechts, in de laatste twee dagen links; vanaf 13:00 met de onderkant gelijk.
    private var popAlignment: Alignment {
        switch (event.day >= 3, event.start >= 13) {
        case (true, true): .bottomLeading
        case (true, false): .topLeading
        case (false, true): .bottomTrailing
        case (false, false): .topTrailing
        }
    }
}

private func demoTime(_ h: Double) -> String { String(format: "%02d:%02d", Int(h), Int((h.truncatingRemainder(dividingBy: 1) * 60).rounded())) }

/// De details van een afspraak, in de stijl van de Popover van de site: licht vlak, ronde hoeken, grijze pillen.
private struct EventPopover: View {
    var event: DemoBoard.Event
    @Environment(\.z) private var z

    var body: some View {
        let color: Color = switch event.kind { case .werk: z.blue; case .prive: z.purple; case .klant: Z.orange }
        VStack(alignment: .leading, spacing: 0) {
            Text(event.title).font(.sf(17, .semibold)).tracking(-0.2).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(DemoBoard.calendar(event.kind)).font(.sf(13)).foregroundStyle(z.ink2)
            }
            .padding(.top, 4).padding(.bottom, 14)
            VStack(spacing: 6) {
                pill("calendar", DemoBoard.dayNames[event.day])
                pill("clock", "\(demoTime(event.start)) – \(demoTime(event.end))")
                if let place = event.place { pill("mappin", place) }
                pill("bell", "15 minuten vooraf")
            }
        }
        .padding(16)
        .frame(width: 270, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(z.dark ? Color(glassHex: 0x1B1C1F) : Color(glassHex: 0xF9F9FA)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(z.line))
        .shadow(color: .black.opacity(z.dark ? 0.5 : 0.12), radius: 18, y: 10)
        .foregroundStyle(z.ink)
    }

    private func pill(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.sf(13, .medium)).frame(width: 18)
            Text(text).font(.sf(13.5, .semibold)).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).frame(height: 36)
        .background(Capsule().fill(z.dark ? .white.opacity(0.08) : .black.opacity(0.06)))
    }
}

/// Afspraak bewerken: alleen weergave, naar "Afspraak maken" op het canvas.
private struct EventEditor: View {
    let event: DemoBoard.Event
    var close: () -> Void
    @State private var title: String
    @State private var place: String
    @State private var calendar: String
    @State private var remind = "15 min"
    @Environment(\.z) private var z

    init(event: DemoBoard.Event, close: @escaping () -> Void) {
        self.event = event
        self.close = close
        _title = State(initialValue: event.title)
        _place = State(initialValue: event.place ?? "")
        _calendar = State(initialValue: DemoBoard.calendar(event.kind))
    }

    var body: some View {
        GlassStage(grid: false, surface: GlassPalette.rgb(z.dark ? 0x08090A : 0xFBFBFC)) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Image(systemName: "calendar").font(.sf(17, .semibold)).foregroundStyle(z.blue)
                    Text("Afspraak").font(.sf(22, .bold)).tracking(-0.4)
                    Spacer()
                    GlassButton(size: .sm, width: 28, action: close) { Image(systemName: "xmark").font(.sf(10, .bold)) }
                }
                field("Titel") { TextField("", text: $title).textFieldStyle(.plain) }
                field("Locatie") { TextField("", text: $place).textFieldStyle(.plain) }
                HStack(spacing: 12) {
                    field("Datum") { Text(DemoBoard.dayNames[event.day]).lineLimit(1) }
                    field("Begin") { Text(demoTime(event.start)).monospacedDigit() }.frame(width: 76)
                    field("Eind") { Text(demoTime(event.end)).monospacedDigit() }.frame(width: 76)
                }
                VStack(alignment: .leading, spacing: 6) {
                    label("Agenda")
                    GlassTabs(options: ["Werk", "Privé", "Klanten"].map { ($0, $0) }, selection: $calendar, size: .sm)
                }
                VStack(alignment: .leading, spacing: 6) {
                    label("Herinnering")
                    GlassTabs(options: ["Geen", "15 min", "1 uur", "1 dag"].map { ($0, $0) }, selection: $remind, size: .sm)
                }
                HStack(spacing: 8) {
                    Button("Verwijder") {}.buttonStyle(.plain).font(.sf(13, .semibold)).foregroundStyle(Color(glassHex: 0xB4234A))
                    Spacer()
                    GlassButton(size: .sm, action: close) { Text("Annuleer").font(.sf(13, .semibold)) }
                    GlassButton(material: .tinted(GlassPalette.blueRGB), size: .sm, action: close) { Text("Bewaar").font(.sf(13, .semibold)) }
                }
                .padding(.top, 4)
            }
            .padding(24)
        }
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(z.dark ? .white.opacity(0.14) : .black.opacity(0.18), lineWidth: 0.5))
        .shadow(color: .black.opacity(z.dark ? 0.7 : 0.3), radius: 30, y: 20)
        .background { Button("", action: close).keyboardShortcut(.cancelAction).opacity(0) }
    }

    private func label(_ t: String) -> some View { Text(t).font(.sf(12, .semibold)).foregroundStyle(z.blue) }

    private func field<V: View>(_ name: String, @ViewBuilder _ value: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            label(name)
            value().font(.sf(13.5))
                .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 7).fill(z.surface))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(z.dark ? .white.opacity(0.14) : .black.opacity(0.14)))
        }
    }
}

/// De tijdlijn onder de agenda: 60 dagen, links vandaag; hoe drukker, hoe hoger het oranje streepje.
private struct Timeline: View {
    @State private var hover: Int?
    @State private var picked: Int?
    @Environment(\.z) private var z

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(DemoBoard.days.enumerated()), id: \.offset) { i, day in
                mark(day.count, lit: hover == i || picked == i)
                    .scaleEffect(magnify(i), anchor: .bottom)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .contentShape(Rectangle())
                    .onHover { hover = $0 ? i : (hover == i ? nil : hover) }
                    .onTapGesture { picked = picked == i ? nil : i }
                    .overlay(alignment: .top) {
                        if hover == i {
                            Text(day.label).font(.sf(11, .semibold)).fixedSize()
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Capsule().fill(z.surface).shadow(color: .black.opacity(0.12), radius: 6, y: 4))
                                .overlay(Capsule().strokeBorder(z.line, lineWidth: 0.5))
                                .offset(y: -36)
                                .transition(.opacity.combined(with: .offset(y: 4)))
                        }
                    }
            }
        }
        .frame(height: 34)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: hover)
    }

    /// Als het Dock: groot onder de muis, aflopend over drie buren.
    private func magnify(_ i: Int) -> CGFloat {
        guard let hover else { return 1 }
        return abs(i - hover) < 4 ? [1.8, 1.5, 1.25, 1.1][abs(i - hover)] : 1
    }

    @ViewBuilder
    private func mark(_ count: Int?, lit: Bool) -> some View {
        switch count {
        case nil: Circle().fill(z.ink3.opacity(lit ? 0.8 : 0.45)).frame(width: 5, height: 5)
        case 0?: Circle().strokeBorder(Z.orange, lineWidth: 1.5).frame(width: 6, height: 6)
        case 1?: Circle().fill(lit ? z.ink : Z.orange).frame(width: 5, height: 5)
        case let n?: Capsule().fill(lit ? z.ink : Z.orange).frame(width: lit ? 3 : 2, height: 6 + Double(n - 2) * 3.6)
        }
    }
}

// MARK: Tijd schrijven

private struct TijdSchrijvenPanel: View {
    @State private var checked: Set<String> = []
    @Environment(\.z) private var z

    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tijd schrijven").font(.sf(17, .semibold))
                        Text("Nog te factureren").font(.sf(13)).foregroundStyle(z.ink2)
                    }
                    Spacer()
                    HoverIcon(system: "square.and.arrow.up", size: 14)
                    HoverIcon(system: "plus", size: 15).foregroundStyle(z.blue)
                }
                VStack(spacing: 0) {
                    ForEach(DemoBoard.entries, id: \.who) { e in
                        EntryRow(entry: e, done: Binding(get: { checked.contains(e.who) },
                                                         set: { if $0 { checked.insert(e.who) } else { checked.remove(e.who) } }))
                    }
                }
                .padding(.top, 12)
                Spacer()
                Rectangle().fill(z.line).frame(height: 1)
                HStack(alignment: .firstTextBaseline) {
                    Text("Totaal").foregroundStyle(z.ink2)
                    Spacer()
                    Text("4:00").font(.sf(36, .semibold)).tracking(-0.9)
                }
                .padding(.top, 10)
            }
            .padding(20)
        }
    }
}

private struct EntryRow: View {
    var entry: DemoBoard.Entry
    @Binding var done: Bool
    @State private var hover = false
    @Environment(\.z) private var z

    var body: some View {
        HStack(spacing: 10) {
            GlassCheckbox(isOn: $done, box: 12, circle: true, subtle: true)
            if let logo = entry.logo {
                Text(logo).font(.sf(9, .semibold)).foregroundStyle(z.ink2).frame(width: 18, height: 18)
                    .background(RoundedRectangle(cornerRadius: 3.5).fill(z.muted))
                    .overlay(RoundedRectangle(cornerRadius: 3.5).strokeBorder(z.line))
            } else {
                Color.clear.frame(width: 18, height: 18)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(entry.who).font(.sf(14))
                    Text(entry.when).font(.sf(12)).foregroundStyle(z.ink3)
                }
                Text(entry.what).font(.sf(13.5)).foregroundStyle(z.ink2)
            }
            .opacity(done ? 0.45 : 1)
            Spacer()
            Image(systemName: "chevron.down").font(.sf(10, .semibold)).foregroundStyle(z.ink3)
            Text("\(entry.hours) u").font(.sf(14)).monospacedDigit().frame(width: 56, alignment: .trailing)
            HoverIcon(system: "doc.on.doc", size: 13)
        }
        .padding(.vertical, 6).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover ? (z.dark ? .white.opacity(0.05) : .black.opacity(0.035)) : .clear))
        .padding(.horizontal, -8)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}

// MARK: Opstellen

struct GlassDemoOpstelPage: View {
    @State private var signature = true
    @State private var bold = false
    @State private var italic = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let z = Z(dark: scheme == .dark)
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Beantwoorden").font(.sf(17, .semibold))
                HStack(spacing: 8) {
                    GlassButton(size: .sm, action: {}) { Label("Bijlage", systemImage: "paperclip").font(.sf(13, .semibold)) }
                    HStack(spacing: 6) { GlassCheckbox(isOn: $signature, box: 18); Text("Handtekening").font(.sf(12.5, .medium)).fixedSize() }
                    GlassDot(size: 30) { Image(systemName: "sparkle").font(.sf(13, .semibold)).foregroundStyle(Z.orange) }
                        .help("Controleer")
                    GlassDot(size: 30) { Image(systemName: "trash").font(.sf(13, .medium)) }
                    Spacer()
                    GlassButton(size: .sm, foreground: z.blue, action: {}) {
                        HStack(spacing: 6) { Image(systemName: "repeat"); Text("Opvolgen · 3 dagen"); Image(systemName: "chevron.down").font(.sf(9, .bold)) }
                            .font(.sf(13, .semibold)).lineLimit(1).fixedSize()
                    }
                    GlassButton(material: .tinted(GlassPalette.blueRGB), size: .sm, action: {}) {
                        HStack(spacing: 6) { Image(systemName: "paperplane"); Text("Verstuur"); Text("⌘↩").opacity(0.7) }.font(.sf(13, .semibold)).lineLimit(1).fixedSize()
                    }
                    GlassDot(size: 32) { Image(systemName: "clock").font(.sf(14, .medium)) }
                }
            }
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 12)
            .glassSurface(GlassPalette.rgb(scheme == .dark ? 0x08090A : 0xFBFBFC))
            .background(z.bg)
            .overlay(alignment: .bottom) { Rectangle().fill(z.line).frame(height: 1) }

            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    field("Aan:") {
                        Text("Lotte de Wit").font(.sf(13, .medium)).foregroundStyle(GlassPalette.blue).padding(.horizontal, 8).frame(height: 22)
                            .background(Capsule().fill(GlassPalette.blue.opacity(0.1)))
                    } extra: {
                        HStack(spacing: 6) { Text("Cc"); Text("Bcc") }.font(.sf(13, .medium)).foregroundStyle(GlassPalette.blue)
                    }
                    field("Van:") { Text(verbatim: "Support (support@voorbeeld.nl)").font(.sf(13, .medium)).foregroundStyle(GlassPalette.blue) } extra: { EmptyView() }
                    field("Onderwerp:") { Text("Re: Kassa valt steeds uit").font(.sf(13)).foregroundStyle(Color(glassHex: 0x0B0B0C)) } extra: { EmptyView() }
                    HStack(spacing: 2) {
                        FormatButton(system: "bold", on: $bold)
                        FormatButton(system: "italic", on: $italic)
                        FormatButton(system: "underline", on: .constant(false))
                        FormatButton(system: "strikethrough", on: .constant(false))
                        Divider().frame(height: 16).padding(.horizontal, 6)
                        MenuBox(title: "SF Pro", width: 84)
                        MenuBox(title: "13", width: 44).padding(.leading, 6)
                        Divider().frame(height: 16).padding(.horizontal, 6)
                        FormatButton(system: "list.bullet", on: .constant(false))
                        FormatButton(system: "link", on: .constant(false))
                    }
                    .padding(.horizontal, 16).padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.08)).frame(height: 1) }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Hoi Lotte,")
                        (Text("Vervelend! Ik kom vanmiddag om half drie langs om naar de kassa te kijken. Laat de kassa tot die tijd gewoon aan staan.")
                         + Text(" Mocht het eerder kunnen, dan bel ik je.").foregroundColor(Color(glassHex: 0x9A9AA2)))
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Met vriendelijke groet,")
                            Text("Gerrit Hoek").font(.sf(13.5, .semibold)).foregroundStyle(Color(glassHex: 0x0B0B0C))
                            Text("GH ICT · 06 12 34 56 78")
                        }
                        .foregroundStyle(Color(glassHex: 0x66666E)).padding(.top, 6)
                    }
                    .font(.sf(13.5)).lineSpacing(3).foregroundStyle(Color(glassHex: 0x0B0B0C))
                    .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 20)
                    .textSelection(.enabled)
                }
                .mailPaper(z)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Lotte de Wit").font(.sf(13, .semibold))
                        Spacer()
                        Text("zaterdag 13 dec 09:41").font(.sf(12)).foregroundStyle(Color(glassHex: 0x6E6E75))
                    }
                    Text("Sinds vanochtend valt de kassa om de paar minuten uit. Hij start daarna vanzelf weer op, maar we verliezen dan de bon die openstaat…")
                        .font(.sf(13)).foregroundStyle(Color(glassHex: 0x66666E)).lineSpacing(2)
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
                .foregroundStyle(Color(glassHex: 0x0B0B0C))
                .mailPaper(z)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(z.stage)
        }
        .frame(width: 840, height: 640)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(z.line))
        .shadow(color: .black.opacity(z.dark ? 0.5 : 0.14), radius: 30, y: 18)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .foregroundStyle(z.ink)
        .environment(\.z, z)
    }

    private func field<V: View, E: View>(_ label: String, @ViewBuilder value: () -> V, @ViewBuilder extra: () -> E) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.sf(13)).foregroundStyle(Color(glassHex: 0x6E6E75))
            value()
            Spacer()
            extra()
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.1)).frame(height: 0.5) }
    }
}

private extension View {
    /// Een mail is altijd wit papier (ook in donker), met de rand en schaduw van het canvas.
    func mailPaper(_ z: Z) -> some View {
        background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white).shadow(color: z.shadow, radius: 4, y: 2))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(z.line))
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

private struct FormatButton: View {
    var system: String
    @Binding var on: Bool
    @State private var hover = false
    var body: some View {
        Image(systemName: system).font(.sf(13, .medium))
            .foregroundStyle(on ? GlassPalette.blue : Color(glassHex: 0x66666E))
            .frame(width: 28, height: 26)
            .background(RoundedRectangle(cornerRadius: 5).fill(on ? GlassPalette.blue.opacity(0.1) : hover ? .black.opacity(0.05) : .clear))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture { on.toggle() }
            .animation(.easeOut(duration: 0.12), value: hover)
    }
}

/// Een keuzevakje zoals op het canvas (lettertype, grootte); doet niets.
private struct MenuBox: View {
    var title: String
    var width: CGFloat
    @State private var hover = false
    var body: some View {
        HStack {
            Text(title).font(.sf(12))
            Spacer(minLength: 4)
            Image(systemName: "chevron.down").font(.sf(8, .bold))
        }
        .foregroundStyle(Color(glassHex: 0x0B0B0C))
        .padding(.horizontal, 8)
        .frame(width: width, height: 26)
        .background(RoundedRectangle(cornerRadius: 5).fill(hover ? .black.opacity(0.04) : .clear))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.black.opacity(0.1)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}
