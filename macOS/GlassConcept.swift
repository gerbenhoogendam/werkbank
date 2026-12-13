import SwiftUI

// Concept "Zwoegbank in glas": de componenten van Liquid Glass UI (MIT) nagebouwd in SwiftUI, met verzonnen
// gegevens. Los venster (menu Venster › Glasconcept); raakt geen echte gegevens.

struct GlassConceptView: View {
    enum Page: String, CaseIterable { case demo = "Demo", opstellen = "Opstellen", werkbank = "Werkbank", afspraak = "Afspraak", taak = "Taak", componenten = "Componenten" }

    // (Testen: `-glasPage Taak` begint op die pagina.)
    @State private var page = Page(rawValue: UserDefaults.standard.string(forKey: "glasPage") ?? "") ?? .demo
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = GlassPalette(dark: scheme == .dark)
        VStack(spacing: 0) {
            GlassStage(grid: false) {
                HStack {
                    Text("Zwoegbank").font(.calSans(24)).foregroundStyle(palette.text)
                    Spacer()
                    GlassTabs(options: Page.allCases.map { ($0, $0.rawValue) }, selection: $page)
                }
                .padding(.horizontal, 24)
                .frame(height: 72)
            }
            .frame(height: 72)
            if page == .demo {
                // Past altijd in het venster en schaalt mee, zoals de echte werkbank.
                GlassDemoWerkbankPage().padding(20)
            } else {
            ScrollView {
                Group {
                    switch page {
                    case .demo: EmptyView()
                    case .opstellen: GlassDemoOpstelPage()
                    case .werkbank: GlassWerkbankPage()
                    case .afspraak: GlassAfspraakPage()
                    case .taak: GlassTaakPage()
                    case .componenten: GlassComponentsPage()
                    }
                }
                .padding(24)
            }
            }
        }
        .background(palette.background)
        .foregroundStyle(palette.text)
    }
}

/// Het previewkader van de site: rand, kop met "Preview" en een bestandsnaam, en een vlak met raster.
struct GlassPreview<Content: View>: View {
    var file: String
    var grid = true
    var minHeight: CGFloat = 340
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = GlassPalette(dark: scheme == .dark)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Preview")
                    .font(.geist(12, .medium))
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(Capsule().fill(palette.well))
                Spacer()
                Text(file).font(.geistMono(12)).foregroundStyle(palette.muted)
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            Divider().overlay(palette.border)
            GlassStage(grid: grid) {
                content.padding(48)
            }
            .frame(minHeight: minHeight)
        }
        .background(palette.background)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(palette.border))
    }
}

struct GlassComponentsPage: View {
    @State private var range = "week"

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 24), GridItem(.flexible(), spacing: 24)], spacing: 24) {
            GlassPreview(file: "glass-button-clear.tsx") {
                GlassButton("Play", icon: .play, iconFirst: true, material: .clear(tint: 0), size: .xl) {}
            }
            GlassPreview(file: "glass-button-tinted.tsx", grid: false) {
                VStack(spacing: 40) {
                    HStack(spacing: 12) {
                        GlassButton("Continue", material: .tinted(GlassPalette.rgb(0x155DFC)), size: .lg) {}
                        GlassButton("Deploy to production", material: .tinted(GlassPalette.blueRGB), size: .lg) {}
                    }
                    HStack(spacing: 12) {
                        GlassButton("Small", material: .tinted(GlassPalette.rgb(0x009966)), size: .sm) {}
                        GlassButton("Medium", material: .tinted(GlassPalette.rgb(0x009966)), size: .md) {}
                        GlassButton("Large", material: .tinted(GlassPalette.rgb(0x009966)), size: .lg) {}
                        GlassButton("Snooze", material: .tinted(GlassPalette.orangeRGB), size: .xl) {}
                    }
                }
            }
            GlassPreview(file: "glass-tabs-basic.tsx") {
                GlassTabs(options: [("day", "Day"), ("week", "Week"), ("month", "Month")], selection: $range)
            }
            GlassPreview(file: "glass-button-props.tsx") {
                HStack(spacing: 12) {
                    GlassButton("Get started", icon: .arrowRight) {}
                    GlassButton(icon: .add, width: 40) {}
                }
            }
        }
    }
}

// MARK: Gegevens (verzonnen)

private enum Demo {
    static let clients = ["Bakkerij Voorbeeld", "Studio Noord", "Van Dam Advies", "Intern"]
    struct Task: Identifiable { let id: Int; var title: String; var client: String; var col: String; var done: Bool; var mail = false }
    static let tasks: [Task] = [
        .init(id: 1, title: "Offerte huisstijl afronden", client: "Bakkerij Voorbeeld", col: "vandaag", done: false, mail: true),
        .init(id: 2, title: "Factuur november versturen", client: "Van Dam Advies", col: "vandaag", done: false),
        .init(id: 3, title: "Teksten homepage nalopen", client: "Studio Noord", col: "vandaag", done: true),
        .init(id: 4, title: "Vraag over hosting beantwoorden", client: "Bakkerij Voorbeeld", col: "inbox", done: false, mail: true),
        .init(id: 5, title: "Logo in hoge resolutie aanleveren", client: "Studio Noord", col: "inbox", done: false, mail: true),
        .init(id: 6, title: "Domein verlengen", client: "Intern", col: "later", done: false),
        .init(id: 7, title: "Portfolio bijwerken", client: "Intern", col: "later", done: false),
    ]
    static let entries = [("Studio Noord", "Teksten homepage", 95), ("Bakkerij Voorbeeld", "Offerte huisstijl", 70),
                          ("Van Dam Advies", "Overleg", 45), ("Intern", "Mail", 30)]
    struct Event { let start: Double; let end: Double; let title: String; let place: String; var blue = false }
    static let events: [Event] = [
        .init(start: 9, end: 9.5, title: "Stand-up", place: "Online"),
        .init(start: 11, end: 12, title: "Overleg Van Dam Advies", place: "Kantoor"),
        .init(start: 14, end: 15, title: "Kennismaking Studio Noord", place: "Havenstraat 12", blue: true),
        .init(start: 16.5, end: 17, title: "Bellen Bakkerij Voorbeeld", place: "Telefoon"),
    ]
    static func hm(_ mins: Int) -> String { "\(mins / 60):" + String(format: "%02d", mins % 60) }
    static func at(_ h: Double) -> String { "\(Int(h)):" + (h.truncatingRemainder(dividingBy: 1) > 0 ? "30" : "00") }
}

/// Een paneel van het concept: `rounded-[28px] bg-stage`, titel 19 pt semibold.
private struct GlassPanel<Aside: View, Content: View>: View {
    var title: String
    @ViewBuilder var aside: Aside
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.geist(19, .semibold)).tracking(-0.38)
                Spacer()
                aside
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(GlassPalette(dark: scheme == .dark).stage)
        .clipShape(RoundedRectangle(cornerRadius: 28))
    }
}

private struct Muted: View {
    var text: String
    var size: CGFloat = 14
    @Environment(\.colorScheme) private var scheme
    var body: some View { Text(text).font(.geist(size)).foregroundStyle(GlassPalette(dark: scheme == .dark).muted) }
}

// MARK: Werkbank

struct GlassWerkbankPage: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            TijdPanel()
            TakenPanel()
            AgendaPanel()
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct TijdPanel: View {
    @State private var client = "Bakkerij Voorbeeld"
    @State private var running = true
    @State private var secs = 1 * 3600 + 12 * 60 + 40
    @State private var choosing = false
    @Environment(\.colorScheme) private var scheme
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        let palette = GlassPalette(dark: scheme == .dark)
        let total = Demo.entries.reduce(0) { $0 + $1.2 } + secs / 60
        GlassPanel(title: "Tijd") {
            if running { GlassBadge(text: "Loopt") } else { Muted(text: "Gepauzeerd") }
        } content: {
            GlassStage(rows: 8) {
                VStack(spacing: 28) {
                    VStack(spacing: 8) {
                        Text("\(secs / 3600):" + String(format: "%02d:%02d", secs % 3600 / 60, secs % 60))
                            .font(.geist(60, .semibold)).tracking(-1.5).monospacedDigit()
                        Muted(text: client)
                    }
                    GlassButton(client, material: .clear(tint: 0.6), size: .md) { choosing = true }
                        .popover(isPresented: $choosing, arrowEdge: .bottom) {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(Demo.clients, id: \.self) { c in
                                    Button { client = c; choosing = false } label: {
                                        Text(c).font(.geist(14, c == client ? .semibold : .regular))
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.horizontal, 12).frame(height: 32)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(6).frame(width: 220)
                        }
                    GlassButton(running ? "Pauze" : "Start", icon: running ? .pause : .play, iconFirst: true,
                                material: .clear(tint: 0), size: .xl) { running.toggle() }
                }
                .padding(.horizontal, 24).padding(.vertical, 32)
            }
            VStack(spacing: 0) {
                Divider().overlay(palette.border)
                HStack(alignment: .firstTextBaseline) {
                    Text("Vandaag").font(.geist(14, .medium))
                    Spacer()
                    (Text(Demo.hm(total)).font(.geist(14, .semibold)).foregroundColor(palette.text)
                        + Text(" van 8:00").font(.geist(14)).foregroundColor(palette.muted)).monospacedDigit()
                }
                .padding(.top, 16)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(palette.dark ? Color.white.opacity(0.1) : Color.black.opacity(0.07))
                        Capsule().fill(GlassPalette.blue).frame(width: g.size.width * min(1, Double(total) / 480))
                    }
                }
                .frame(height: 6).padding(.top, 8)
                VStack(spacing: 0) {
                    ForEach(Demo.entries, id: \.1) { e in
                        HStack(alignment: .firstTextBaseline) {
                            (Text(e.0).font(.geist(14, .medium)) + Text(" · \(e.1)").font(.geist(14)).foregroundColor(palette.muted))
                                .lineLimit(1)
                            Spacer()
                            Muted(text: Demo.hm(e.2)).monospacedDigit()
                        }
                        .padding(.vertical, 6)
                    }
                }
                .padding(.top, 16)
            }
            .padding(.horizontal, 24).padding(.bottom, 24)
        }
        .onReceive(tick) { _ in if running { secs += 1 } }
    }
}

private struct TakenPanel: View {
    @State private var col = "vandaag"
    @State private var tasks = Demo.tasks
    @State private var draft = ""
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = GlassPalette(dark: scheme == .dark)
        let count = { (c: String) in tasks.filter { $0.col == c && !$0.done }.count }
        GlassPanel(title: "Taken") {
            Muted(text: "\(count(col)) open").monospacedDigit()
        } content: {
            GlassStage(grid: false) {
                VStack(spacing: 0) {
                    GlassTabs(options: [("inbox", "Inbox \(count("inbox"))"), ("vandaag", "Vandaag"), ("later", "Later")],
                              selection: $col)
                        .padding(.top, 24)
                    VStack(spacing: 0) {
                        ForEach($tasks) { $t in
                            if t.col == col {
                                HStack(spacing: 4) {
                                    GlassCheckbox(isOn: $t.done, circle: true).padding(.trailing, 8)
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(t.title).font(.geist(15, .medium)).strikethrough(t.done).lineLimit(1)
                                        HStack(spacing: 6) {
                                            if t.mail { GlassIconView(icon: .mail, size: 14) }
                                            Text(t.client).font(.geist(12))
                                        }
                                        .foregroundStyle(palette.muted)
                                    }
                                    .opacity(t.done ? 0.45 : 1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12).padding(.vertical, 10)
                            }
                        }
                    }
                    .padding(.horizontal, 12).padding(.top, 20)
                    Spacer(minLength: 16)
                    HStack(spacing: 8) {
                        TextField("Nieuwe taak", text: $draft)
                            .textFieldStyle(.plain)
                            .font(.geist(14))
                            .padding(.horizontal, 16)
                            .frame(height: 40)
                            .background(Capsule().fill(palette.well))
                            .onSubmit(add)
                        GlassButton("Toevoegen", icon: .add, iconFirst: true, material: .tinted(GlassPalette.blueRGB), action: add)
                    }
                    .padding(.horizontal, 24).padding(.bottom, 24)
                }
            }
        }
    }

    private func add() {
        let title = draft.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        tasks.insert(.init(id: Int.random(in: 100...9999), title: title, client: "Intern", col: col, done: false), at: 0)
        draft = ""
    }
}

private struct AgendaPanel: View {
    @State private var day = "vandaag"
    @Environment(\.colorScheme) private var scheme
    private let hours = Array(8...17)
    private let rowH = 52.0

    var body: some View {
        let palette = GlassPalette(dark: scheme == .dark)
        let events = day == "vandaag" ? Demo.events
            : Demo.events.prefix(2).enumerated().map { i, e in Demo.Event(start: e.start + 1 + Double(i), end: e.end + 1 + Double(i), title: e.title, place: e.place) }
        GlassPanel(title: "Agenda") {
            Muted(text: "ma 14 dec")
        } content: {
            GlassStage(grid: false) {
                VStack(spacing: 24) {
                    GlassTabs(options: [("vandaag", "Vandaag"), ("morgen", "Morgen")], selection: $day)
                    ZStack(alignment: .topLeading) {
                        ForEach(Array(hours.enumerated()), id: \.offset) { i, h in
                            HStack(alignment: .top, spacing: 12) {
                                Muted(text: "\(h):00", size: 12).monospacedDigit().frame(width: 36, alignment: .trailing).offset(y: -8)
                                Rectangle().fill(palette.border).frame(height: 1)
                            }
                            .offset(y: Double(i) * rowH)
                        }
                        ForEach(events, id: \.title) { e in
                            VStack(alignment: .leading, spacing: 0) {
                                Text(e.title).font(.geist(14, .semibold)).lineLimit(1)
                                if e.end - e.start >= 1 {
                                    Text("\(Demo.at(e.start))–\(Demo.at(e.end)) · \(e.place)").font(.geist(12)).opacity(0.75).lineLimit(1)
                                }
                            }
                            .foregroundStyle(e.blue ? .white : palette.text)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 12)
                                .fill(e.blue ? GlassPalette.blue : (palette.dark ? .white.opacity(0.08) : .black.opacity(0.06))))
                            .frame(height: (e.end - e.start) * rowH - 4)
                            .padding(.leading, 48)
                            .offset(y: (e.start - 8) * rowH + 2)
                        }
                    }
                    .frame(height: rowH * Double(hours.count), alignment: .topLeading)
                }
                .padding(24)
            }
        }
    }
}

// MARK: Afspraak

struct GlassAfspraakPage: View {
    @State private var from = "kantoor"
    @State private var remind = true
    @State private var sent = 0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = GlassPalette(dark: scheme == .dark)
        let travel = from == "kantoor" ? 25 : 40
        let leave = 14 * 60 - travel - 5
        VStack(spacing: 12) {
            GlassStage(cols: 17, rows: 7) {
                VStack(spacing: 24) {
                    HStack(spacing: 8) { GlassIconView(icon: .calendar); Text("maandag 14 december") }
                        .font(.geist(14)).foregroundStyle(palette.muted)
                    Text("Kennismaking Studio Noord")
                        .font(.calSans(40)).tracking(-0.4).multilineTextAlignment(.center).frame(maxWidth: 420)
                    Text("14:00 – 15:00").font(.geist(24, .medium)).monospacedDigit()
                    HStack(spacing: 8) {
                        GlassButton("Bewerk", icon: .edit, iconFirst: true) {}
                        GlassButton("Verplaats", icon: .clock, iconFirst: true) {}
                        GlassButton("Contact", icon: .call, iconFirst: true, material: .clear(tint: 0)) {}
                        GlassButton(icon: .more, width: 40) {}
                    }
                }
                .padding(.horizontal, 24).padding(.top, 48).padding(.bottom, 40)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28))
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    row(.location, "Havenstraat 12", "Voorbeeldstad")
                    row(.mail, "Sanne de Vries", "sanne@voorbeeld.nl")
                    Divider().overlay(palette.border)
                    HStack(alignment: .top, spacing: 12) {
                        GlassSwitch(isOn: $remind)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Herinnering").font(.geist(14, .medium))
                            Muted(text: "30 minuten vooraf", size: 13)
                        }
                    }
                    .padding(.top, 16).padding(.bottom, 8)
                }
                .padding(.horizontal, 24).padding(.vertical, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(GlassStage(grid: false) { Color.clear })
                .clipShape(RoundedRectangle(cornerRadius: 28))
                GlassStage(grid: false) {
                    VStack(spacing: 20) {
                        HStack {
                            HStack(spacing: 8) { GlassIconView(icon: .car, size: 20); Text("Reistijd").font(.geist(15, .medium)) }
                            Spacer()
                            GlassTabs(options: [("kantoor", "Kantoor"), ("thuis", "Thuis")], selection: $from, size: .sm)
                        }
                        VStack(spacing: 8) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("\(travel)").font(.geist(60, .semibold)).tracking(-1.5).monospacedDigit()
                                    .contentTransition(.numericText(value: Double(travel)))
                                    .animation(.spring(response: 0.45, dampingFraction: 0.8), value: travel)
                                Text("min").font(.geist(24, .medium)).foregroundStyle(palette.muted)
                            }
                            Muted(text: "Vertrek om \(leave / 60):" + String(format: "%02d", leave % 60)).monospacedDigit()
                        }
                        HStack(spacing: 8) {
                            GlassButton(["Stuur bevestiging", "Versturen", "Verstuurd"][sent], material: .tinted(GlassPalette.blueRGB), size: .lg) {
                                guard sent == 0 else { return }
                                sent = 1
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { sent = 2 }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { sent = 0 }
                            }
                            GlassButton(icon: .arrowRight, material: .tinted(GlassPalette.blueRGB), size: .lg, width: 48) {}
                        }
                    }
                    .padding(24)
                }
                .clipShape(RoundedRectangle(cornerRadius: 28))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 768)
        .frame(maxWidth: .infinity)
    }

    private func row(_ icon: GlassIcon, _ title: String, _ sub: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            GlassIconView(icon: icon, size: 20).foregroundStyle(GlassPalette(dark: scheme == .dark).muted).padding(.top, 2)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.geist(15, .medium))
                Muted(text: sub)
            }
        }
        .padding(.vertical, 12)
    }
}

// MARK: Taak

struct GlassTaakPage: View {
    @State private var col = "vandaag"
    @State private var top = true
    @State private var running = false
    @State private var done = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = GlassPalette(dark: scheme == .dark)
        VStack(spacing: 12) {
            GlassStage(grid: false) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        Text("Bakkerij Voorbeeld").font(.geist(14, .semibold))
                        HStack(spacing: 6) { GlassIconView(icon: .mail, size: 14); Text(verbatim: "Uit mail van info@voorbeeld.nl · 12 dec") }
                            .font(.geist(14)).foregroundStyle(palette.muted)
                    }
                    Text("Offerte huisstijl afronden").font(.calSans(40)).tracking(-0.4).padding(.top, 20)
                    Text("Drie varianten logo, kleurenpalet en een korte toelichting per variant. Prijs voor drukwerk apart vermelden. Graag vóór vrijdag terug.")
                        .font(.geist(15)).lineSpacing(15 * 0.7 - 4).foregroundStyle(palette.muted).frame(maxWidth: 560, alignment: .leading)
                        .padding(.top, 20)
                    HStack(alignment: .bottom, spacing: 24) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Kolom").font(.geist(13, .medium)).foregroundStyle(palette.muted)
                            GlassTabs(options: [("inbox", "Inbox"), ("vandaag", "Vandaag"), ("week", "Deze week"), ("later", "Later")],
                                      selection: $col)
                        }
                        Spacer()
                        HStack(alignment: .top, spacing: 12) {
                            GlassSwitch(isOn: $top)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Bovenaan vandaag").font(.geist(14, .medium))
                                Muted(text: "Eerst in de lijst", size: 13)
                            }
                        }
                    }
                    .padding(.top, 32)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 40).padding(.top, 40).padding(.bottom, 32)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28))
            HStack(spacing: 12) {
                GlassStage(cols: 11, rows: 6) {
                    VStack(spacing: 16) {
                        Muted(text: "Tijd op deze taak")
                        Text("1:10").font(.geist(48, .semibold)).tracking(-1.2).monospacedDigit()
                        GlassButton(running ? "Pauze" : "Start", icon: running ? .pause : .play, iconFirst: true,
                                    material: .clear(tint: 0), size: .lg) { running.toggle() }
                    }
                    .padding(.vertical, 40)
                }
                .clipShape(RoundedRectangle(cornerRadius: 28))
                GlassStage(grid: false) {
                    VStack(spacing: 12) {
                        // Op de site een vlakke oranje knop (orange-500), geen glas.
                        Button {} label: {
                            Text("Later").font(.geist(18, .semibold)).foregroundStyle(.white)
                                .frame(maxWidth: .infinity).frame(height: 56)
                                .background(Capsule().fill(GlassPalette.orange))
                        }
                        .buttonStyle(GlassPressStyle())
                        GlassSlideToConfirm(label: "Schuif om af te ronden", done: "Afgerond", confirmed: $done)
                    }
                    .padding(24)
                }
                .clipShape(RoundedRectangle(cornerRadius: 28))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 768)
        .frame(maxWidth: .infinity)
    }
}

/// `press` van de site: iets kleiner zolang hij is ingedrukt.
struct GlassPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.15), value: configuration.isPressed)
    }
}

/// Schuif om te bevestigen: een glazen duim over een goot; aan het eind bevestigd.
struct GlassSlideToConfirm: View {
    var label: String
    var done: String
    @Binding var confirmed: Bool
    @State private var x = 0.0
    @State private var width = 300.0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = GlassPalette(dark: scheme == .dark)
        let h = 56.0, thumb = 48.0
        let travel = max(width - thumb - 8, 1)
        ZStack(alignment: .leading) {
            Capsule().fill(palette.well)
            Text(confirmed ? done : label).font(.geist(15, .semibold)).foregroundStyle(palette.muted)
                .frame(maxWidth: .infinity).opacity(confirmed ? 1 : 1 - x / travel)
            GlassButton(icon: confirmed ? .tick : .arrowRight, material: .clear(tint: 0.6), size: .lg, width: thumb) {}
                .offset(x: 4 + x)
                .simultaneousGesture(DragGesture(minimumDistance: 2)
                    .onChanged { v in if !confirmed { x = min(max(v.translation.width, 0), travel) } }
                    .onEnded { _ in
                        if x > travel * 0.9 {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { x = travel; confirmed = true }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
                                withAnimation(.spring(response: 0.5, dampingFraction: 0.75)) { x = 0; confirmed = false }
                            }
                        } else {
                            withAnimation(.spring(response: 0.5, dampingFraction: 0.58)) { x = 0 }
                        }
                    })
        }
        .frame(height: h)
        .onGeometryChange(for: Double.self, of: { $0.size.width }) { width = $0 }
    }
}

/// Menu-item dat het conceptvenster opent.
struct GlassConceptMenuItem: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Glasconcept") { openWindow(id: "glas") }
    }
}
