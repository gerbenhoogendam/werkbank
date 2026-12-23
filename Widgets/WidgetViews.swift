import AppIntents
import SwiftUI
import WidgetKit

/// De kleuren en letters van Etiket (zoals `Ph` in de app; de extensie kan die niet gebruiken).
enum W {
    /// De extensie heeft geen Nederlandse vertaling: zonder vaste taal werd "ma" "MON".
    static let nl = Locale(identifier: "nl_NL")

    /// Het thema van de app (Limoen, Blauw of Donker, via de gedeelde map).
    static var theme: String { WidgetShare.defaults?.string(forKey: "phone.theme") ?? "" }
    static var isBlue: Bool { theme == "blauw" }
    /// Donker: bruin met korrel, crème tekst, oranje accent. Net als in de app ook vanzelf als het systeem donker
    /// staat: de kleuren hieronder kiezen per weergave (licht of donker) die iOS tekent.
    static var isDark: Bool { theme == "donker" }
    /// Glas: wit glas met Geist, oranje als accent (canvas "Werkbank iOS", pagina Glas).
    static var isGlas: Bool { theme == "glas" }
    static func isDark(_ traits: UITraitCollection) -> Bool { isDark || traits.userInterfaceStyle == .dark }

    private static func rgb(_ hex: UInt32) -> Color {
        Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    private static func ui(_ hex: UInt32, _ alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255,
                alpha: alpha)
    }
    private static func pick(_ light: UInt32, _ dark: UInt32, glas: UInt32? = nil, glasDark: UInt32? = nil) -> Color {
        if isGlas { return Color(UIColor { isDark($0) ? ui(glasDark ?? dark) : ui(glas ?? light) }) }
        return Color(UIColor { isDark($0) ? ui(dark) : ui(light) })
    }

    static var paper: Color { pick(0xF6F6F1, 0x1B1914, glas: 0xF4F4F6, glasDark: 0x1C1D21) }
    static var card: Color { pick(0xFFFFFF, 0x2E2A23, glas: 0xFFFFFF, glasDark: 0x2A2B30) }
    static var ink: Color { pick(0x0B0B0B, 0xEDE8DC, glas: 0x141416, glasDark: 0xF5F5F7) }
    static var ink2: Color { pick(0x55554F, 0xA9A296, glas: 0x5D6068, glasDark: 0xA1A3AA) }
    static var ink3: Color { pick(0x7A7A72, 0x7A7468, glas: 0x8A8D94, glasDark: 0x74777E) }
    static var faint: Color { pick(0xA8A89E, 0x7A7468, glas: 0xA4A6AC, glasDark: 0x63666D) }
    static var line: Color { pick(0xDADAD2, 0x3D372E, glas: 0xD9D9DE, glasDark: 0x34353B) }
    static var well: Color { pick(0xECECE5, 0x131110, glas: 0xE6E7EB, glasDark: 0x141518) }
    /// Zwart dat zwart blijft (het balkje onder knoppen en etiketten); in Glas is dat er niet.
    static var bar: Color { isGlas ? .clear : pick(0x0B0B0B, 0x0B0A08) }
    /// Tekst op het accent (in Glas wit op oranje).
    static var onAccent: Color { isGlas ? .white : Color(red: 0x0B / 255, green: 0x0B / 255, blue: 0x0B / 255) }
    static var lime: Color { pick(isBlue ? 0x2EC5FF : 0xD4FF1E, 0xFF6A01, glas: 0xFF6900, glasDark: 0xFF7A1F) }
    static var olive: Color { pick(isBlue ? 0x004E73 : 0x4F5E00, 0xFF6A01, glas: 0x5D6068, glasDark: 0xA1A3AA) }
    /// Loopt (stop, stip): oranje; in Donker is oranje het accent, dan crème.
    static var late: Color { pick(0xFF6A00, 0xEDE8DC, glas: 0xFF6900, glasDark: 0xFF7A1F) }
    /// Het stipje van een lopende timer: oranje, in licht en donker.
    static let runningDot = rgb(0xFF6A00)
    /// De binnenschaduw van een putje, in donker dieper.
    static var shade: Color { Color(UIColor { ui(0x000000, isDark($0) ? 0.55 : 0.16) }) }

    static func poster(_ size: CGFloat) -> Font {
        isGlas ? .custom("Geist-SemiBold", fixedSize: (size * 0.8).rounded()) : .custom("BebasNeue-Regular", size: size)
    }
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        guard isGlas else { return .system(size: size, weight: weight) }
        let name = switch weight {
        case .semibold, .bold, .heavy, .black: "Geist-SemiBold"
        case .medium: "Geist-Medium"
        default: "Geist-Regular"
        }
        return .custom(name, fixedSize: size < 11 ? size + 1 : size)
    }
    /// Kapitalen in Etiket; in Glas gewone tekst met een hoofdletter.
    static func caps(_ text: String) -> String {
        guard isGlas else { return text.uppercased() }
        let base = text == text.uppercased() ? text.lowercased() : text
        return base.prefix(1).uppercased() + base.dropFirst()
    }

    static let agendaURL = URL(string: "zwoegbank://agenda")!
    static let timeURL = URL(string: "zwoegbank://tijd")!
    static let speakURL = URL(string: "zwoegbank://tijd/inspreken")!

    static func hm(_ seconds: TimeInterval) -> String {
        let minutes = Int(max(0, seconds) / 60)
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    /// Leeg als het vandaag is, anders "MORGEN" of "WO 3".
    static func day(_ date: Date, from now: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return "" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "MORGEN"
        }
        let weekday = date.formatted(.dateTime.weekday(.abbreviated).locale(W.nl)).replacingOccurrences(of: ".", with: "")
        return "\(weekday) \(calendar.component(.day, from: date))".uppercased()
    }

    static func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(W.nl))
    }
}

/// De achtergrond van een widget: het papier, in Donker met lichte korrel (zoals `PhGrain` in de app).
/// Rechthoekig in Etiket, rond in Glas (zoals `PhRect` in de app).
extension String {
    var wCaps: String { W.caps(self) }
}

struct WRect: InsettableShape {
    var radius: CGFloat = 10
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: inset, dy: inset)
        guard W.isGlas else { return Rectangle().path(in: box) }
        return RoundedRectangle(cornerRadius: max(0, min(radius, min(box.width, box.height) / 2)), style: .continuous).path(in: box)
    }

    func inset(by amount: CGFloat) -> WRect { WRect(radius: radius, inset: inset + amount) }
}

extension Text {
    func wTracking(_ amount: CGFloat) -> Text { tracking(W.isGlas ? 0 : amount) }
}

struct WPaper: View {
    @Environment(\.colorScheme) private var scheme
    private static let tile: Image? = {
        let side = 192
        var pixels = [UInt8](repeating: 0, count: side * side)
        for index in pixels.indices { pixels[index] = UInt8.random(in: 0...64) }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        return Image(decorative: image, scale: 3)
    }()

    var body: some View {
        ZStack {
            if W.isGlas {
                // Glas: licht glas, boven iets lichter.
                LinearGradient(colors: scheme == .dark ? [Color(white: 0.17), Color(white: 0.1)] : [.white, Color(white: 0.93)],
                               startPoint: .top, endPoint: .bottom)
            } else {
                W.paper
            }
            if !W.isGlas, W.isDark || scheme == .dark, let tile = Self.tile {
                WRect().fill(ImagePaint(image: tile.interpolation(.none), scale: 1)).opacity(0.19)
            }
        }
    }
}

/// Bijschrift met een streepje ervoor, in olijf.
struct WEyebrow: View {
    let text: String

    var body: some View {
        HStack(spacing: 5) {
            if !W.isGlas { WRect().fill(W.olive).frame(width: 12, height: 1) }
            Text(W.caps(text)).font(W.text(9, .semibold)).wTracking(1.4).foregroundStyle(W.olive).lineLimit(1)
        }
    }
}

/// Uren tegen het dagdoel: een putje met een inktbalk.
struct WGoalBar: View {
    let seconds: TimeInterval
    var height: CGFloat = 7

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                WRect().fill(W.well.shadow(.inner(color: W.shade, radius: 1.5, y: 1.5)))
                WRect().fill(W.isGlas ? W.lime : W.ink)
                    .frame(width: proxy.size.width * min(1, seconds / WidgetSnapshot.dayGoal))
            }
        }
        .frame(height: height)
    }
}

/// De knoppen om tijd te schrijven (ontwerp D3): gelijk, wit met een limoen rand en het zwarte balkje eronder;
/// loopt er een timer, dan vooraan STOP met een oranje rand (opent de stopsheet) en spreken en typen als icoon.
struct WTimeButtons: View {
    var labels = false
    var running = false
    var height: CGFloat = 42

    private var showLabels: Bool { labels && !running }

    var body: some View {
        HStack(spacing: 6) {
            if running {
                Button(intent: StopTimerIntent()) {
                    face(icon: "stop.fill", title: labels ? "STOP" : nil, border: W.late)
                }
                .accessibilityLabel("Timer stoppen")
            }
            Button(intent: SpeakTimeIntent()) {
                face(icon: "mic", title: showLabels ? "SPREKEN" : nil, border: W.lime)
            }
            .accessibilityLabel("Tijd inspreken")
            Button(intent: TypeTimeIntent()) {
                face(icon: "keyboard", title: showLabels ? "TYPEN" : nil, border: W.lime)
            }
            .accessibilityLabel("Tijd typen")
        }
        .buttonStyle(.plain)
        .frame(height: height)
        .padding(.bottom, 3)
    }

    private func face(icon: String, title: String?, border: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: title == nil ? 16 : 13, weight: .medium))
            if let title { Text(W.caps(title)).font(W.text(9.5, .semibold)).wTracking(1.1).lineLimit(1) }
        }
        .foregroundStyle(W.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WRect().fill(W.isGlas ? W.well : W.card))
        .overlay(WRect().strokeBorder(W.isGlas ? (border == W.late ? W.late : .clear) : border, lineWidth: W.isGlas ? 1.5 : 3))
        .background(WRect().fill(W.bar).offset(y: 3))
    }
}

/// Uren vandaag groot, "van 8:00" en de balk; loopt er iets, dan de klant en de lopende tijd erboven.
struct WHours: View {
    let entry: DayEntry
    var size: CGFloat = 50

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let running = entry.running {
                HStack(spacing: 4) {
                    WRect().fill(W.runningDot).frame(width: 6, height: 6)
                    Text(running.client.isEmpty ? W.caps("LOOPT") : running.client.wCaps)
                        .font(W.text(9, .semibold)).wTracking(1.2).foregroundStyle(W.ink).lineLimit(1)
                }
            } else {
                WEyebrow(text: "Vandaag")
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(W.hm(entry.seconds)).font(W.poster(size)).foregroundStyle(W.ink)
                Text("van 8:00").font(W.text(10.5)).foregroundStyle(W.ink2)
            }
            .padding(.top, 4)
            WGoalBar(seconds: entry.seconds).padding(.top, 5)
        }
    }
}

// MARK: - B · Vandaag

struct TodayView: View {
    let entry: DayEntry

    private var day: Date { entry.shownDay }
    private var isToday: Bool { Calendar.current.isDate(day, inSameDayAs: entry.date) }
    private var list: [WidgetSnapshot.Event] { entry.events(on: day) }

    private var rows: [WidgetSnapshot.Event] {
        let list = self.list
        let firstOpen = list.firstIndex { $0.isAllDay || $0.end > entry.date } ?? list.count
        let start = max(0, min(firstOpen - 1, list.count - 5))
        return Array(list.dropFirst(start).prefix(5))
    }

    /// Vandaag of een latere dag: de weekdag, of "Morgen".
    private var eyebrow: String {
        if isToday { return day.formatted(.dateTime.weekday(.abbreviated).locale(W.nl)).replacingOccurrences(of: ".", with: "") }
        let label = W.day(day, from: entry.date)
        return label == "MORGEN" ? "Morgen" : day.formatted(.dateTime.weekday(.abbreviated).locale(W.nl)).replacingOccurrences(of: ".", with: "")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                WEyebrow(text: eyebrow)
                Text(day.formatted(.dateTime.day().locale(W.nl))).font(W.poster(66)).foregroundStyle(W.ink).padding(.top, 4)
                Text(day.formatted(.dateTime.month(.abbreviated).locale(W.nl)).replacingOccurrences(of: ".", with: "").wCaps)
                    .font(W.poster(21)).foregroundStyle(W.ink2)
                Spacer(minLength: 0)
                Text(isToday ? (list.count == 1 ? "1 afspraak" : "\(list.count) afspraken")
                             : (entry.today.isEmpty ? "vandaag niets" : "vandaag klaar"))
                    .font(W.text(10)).foregroundStyle(W.ink2).fixedSize()
            }
            .frame(width: 70, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                if rows.isEmpty {
                    Text("Geen afspraken").font(W.text(12)).foregroundStyle(W.ink3)
                }
                ForEach(rows, id: \.self) { event in row(event) }
                Spacer(minLength: 0)
            }
            // De lijst vult de rest van de breedte: anders staat de hele inhoud gecentreerd met links een leeg stuk.
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .widgetURL(W.agendaURL)
    }

    @ViewBuilder private func row(_ event: WidgetSnapshot.Event) -> some View {
        let past = !event.isAllDay && event.end <= entry.date
        let now = !event.isAllDay && event.start <= entry.date && event.end > entry.date
        let time = event.isAllDay ? "dag" : W.time(event.start)
        if now {
            HStack(spacing: 8) {
                Text(time).fontWeight(.semibold).monospacedDigit().fixedSize().frame(width: 36, alignment: .leading)
                Text(event.title).fontWeight(.semibold).lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(W.text(12))
            .foregroundStyle(W.onAccent)
            .padding(.horizontal, 6)
            .frame(height: 25)
            .background(WRect(radius: 6).fill(W.lime))
            .background(WRect().fill(W.bar).offset(y: 2))
            .overlay(WRect().strokeBorder(W.bar, lineWidth: 1.5))
            .padding(.horizontal, -6)
        } else {
            HStack(spacing: 8) {
                Text(time).monospacedDigit().fixedSize().frame(width: 36, alignment: .leading)
                Text(event.title).lineLimit(1)
            }
            .font(W.text(12))
            .foregroundStyle(past ? W.faint : W.ink)
            .frame(height: 21)
        }
    }
}

// MARK: - C · Tijd

struct TimeView: View {
    let entry: DayEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WHours(entry: entry, size: 36)
            next.padding(.top, 9)
            Spacer(minLength: 6)
            WTimeButtons(labels: false, running: entry.running != nil, height: 40)
        }
        .widgetURL(W.timeURL)
    }

    /// De volgende eigen afspraak op één regel: de tijd op een limoen etiket (zoals in D), de titel erachter.
    @ViewBuilder private var next: some View {
        if let event = entry.next {
            HStack(spacing: 6) {
                Text(W.time(event.start)).font(W.poster(18)).foregroundStyle(W.onAccent)
                    .padding(.horizontal, 4).padding(.top, 1)
                    .background(WRect(radius: 6).fill(W.lime))
                    .background(WRect().fill(W.bar).offset(y: 2))
                let day = W.day(event.start, from: entry.date)
                Text(day.isEmpty ? event.title : "\(day.lowercased()) · \(event.title)")
                    .font(W.text(11, .semibold)).foregroundStyle(W.ink).lineLimit(1)
            }
        } else {
            Text("Geen afspraken meer").font(W.text(11)).foregroundStyle(W.ink3)
        }
    }
}

// MARK: - D · Tijd en volgende

struct TimeNextView: View {
    let entry: DayEntry

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Link(destination: W.timeURL) { WHours(entry: entry, size: 44) }
                Spacer(minLength: 6)
                WTimeButtons(labels: true, running: entry.running != nil, height: 40)
            }
            Link(destination: W.agendaURL) { next }
                .frame(width: 128)
        }
    }

    private var next: some View {
        VStack(alignment: .leading, spacing: 0) {
            let day = entry.next.map { W.day($0.start, from: entry.date) } ?? ""
            Text(W.caps(day.isEmpty ? "VOLGENDE" : "VOLGENDE · \(day)"))
                .font(W.text(8.5, .semibold)).wTracking(1.4).foregroundStyle(W.ink2).lineLimit(1)
            if let event = entry.next {
                // Ontwerp D3: de tijd op een limoen etiket met een balkje eronder.
                // Glas: het etiket is een blok over de hele breedte van het vak.
                Text(W.time(event.start)).font(W.poster(32)).foregroundStyle(W.onAccent)
                    .padding(.horizontal, 5).padding(.top, 2)
                    .frame(maxWidth: W.isGlas ? .infinity : nil)
                    .background(WRect(radius: 9).fill(W.lime))
                    .background(WRect().fill(W.bar).offset(y: 2))
                    .padding(.top, 6)
                Text(event.title).font(W.text(12, .semibold)).foregroundStyle(W.ink).lineLimit(1).padding(.top, 6)
                Spacer(minLength: 4)
                // Daarna nog twee, klein.
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(entry.afterNext, id: \.self) { later in
                        HStack(spacing: 5) {
                            let laterDay = W.day(later.start, from: entry.date)
                            Text(laterDay.isEmpty ? W.time(later.start)
                                                  : "\(laterDay == "MORGEN" ? "morgen" : laterDay.prefix(2).lowercased()) \(W.time(later.start))")
                                .fontWeight(.semibold)
                            Text(later.title).lineLimit(1)
                        }
                        .font(W.text(9.5))
                        .foregroundStyle(W.ink2)
                    }
                }
            } else {
                Text("Niets meer").font(W.text(12)).foregroundStyle(W.ink3).padding(.top, 6)
                Spacer(minLength: 0)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(WRect().fill(W.well.shadow(.inner(color: W.shade, radius: 2, y: 2))))
    }
}

// MARK: - F · Vergrendelscherm

struct LockSpeakView: View {
    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            Image(systemName: "mic.fill").font(.system(size: 22, weight: .medium))
        }
        .widgetURL(W.speakURL)
        .accessibilityLabel("Tijd inspreken")
    }
}

struct LockHoursView: View {
    let entry: DayEntry

    var body: some View {
        Gauge(value: min(1, entry.seconds / WidgetSnapshot.dayGoal)) {
            Text("Uren")
        } currentValueLabel: {
            Text(W.hm(entry.seconds))
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetURL(W.timeURL)
    }
}

struct LockNextView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DayEntry

    var body: some View {
        Group {
            if family == .accessoryInline {
                if let event = entry.next {
                    let day = W.day(event.start, from: entry.date).lowercased()
                    Label("\(day.isEmpty ? "" : day + " ")\(W.time(event.start)) \(event.title)", systemImage: "calendar")
                } else {
                    Label("Geen afspraken meer", systemImage: "calendar")
                }
            } else if let event = entry.next {
                VStack(alignment: .leading, spacing: 1) {
                    let day = W.day(event.start, from: entry.date).lowercased()
                    Text("\(day.isEmpty ? "" : day + " ")\(W.time(event.start)) – \(W.time(event.end))")
                        .font(.caption2.weight(.semibold))
                    Text(event.title).font(.headline).lineLimit(1)
                    if !event.location.isEmpty { Text(event.location).font(.caption2).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("Geen afspraken meer").font(.headline)
            }
        }
        .widgetURL(W.agendaURL)
    }
}

