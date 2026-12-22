import AppKit
import SwiftUI

/// Een kleur in de tijdlijn: het vlak en de inkt erop, licht en donker (0xRRGGBB). Wat er op de Mac gebeurde
/// (Appgebruik, de rijen per app, Gekopieerd) heeft de kleur van de app, uit zijn icoon; voor wie het was (TeamViewer,
/// Bellen, Agenda, Geschreven, de klant op een kaart) de kleur van de klant, vast per naam zoals op het ontwerp.
/// Zonder kleur of klant grijs.
struct TimelineTint: Hashable {
    let bgLight: UInt32
    let fgLight: UInt32
    let bgDark: UInt32
    let fgDark: UInt32

    /// Voor gewone weergaven (kaarten, stippen, het rondje bij een klant): schakelt zelf mee met licht en donker.
    var bg: Color { .dynamic(light: bgLight, dark: bgDark) }
    var fg: Color { .dynamic(light: fgLight, dark: fgDark) }

    // Voor het tekenen van de banen: vaste kleuren. Een kleur die zelf licht of donker kiest wordt in een Canvas bij
    // elke vulling opnieuw uitgezocht; gemeten was dat bijna de helft van de tijd bij zoomen.
    func bg(dark: Bool) -> Color { Color(hex: dark ? bgDark : bgLight) }
    func fg(dark: Bool) -> Color { Color(hex: dark ? fgDark : fgLight) }
    /// Open: het vlak, licht.
    func open(dark: Bool) -> Color { Color(hex: dark ? bgDark : bgLight, opacity: 0.45) }
    /// Invoer (muis of toetsenbord): het vlak met een deel inkt erdoor.
    func input(dark: Bool) -> Color {
        Color(hex: dark ? Self.mix(bgDark, fgDark, Self.inputShare) : Self.mix(bgLight, fgLight, Self.inputShare))
    }

    /// Een stip (iets gekopieerds op de baan, een regel in de kolom): tussen vlak en inkt in. De inkt zelf is zo donker
    /// dat een blauwe en een grijze stip van tien punten allebei zwart lijken.
    var dot: Color {
        .dynamic(light: Self.mix(bgLight, fgLight, Self.dotShare), dark: Self.mix(bgDark, fgDark, Self.dotShare))
    }
    func dot(dark: Bool) -> Color {
        Color(hex: dark ? Self.mix(bgDark, fgDark, Self.dotShare) : Self.mix(bgLight, fgLight, Self.dotShare))
    }

    /// Vaste volgorde bij het tekenen (anders wisselt per beeld welke kleur bovenop ligt).
    var order: UInt64 { UInt64(bgLight) << 32 | UInt64(fgLight) }

    private static let inputShare = 0.28
    private static let dotShare = 0.62

    /// De kleuren per klant van het ontwerp.
    static let clients: [TimelineTint] = [
        TimelineTint(bgLight: 0xDCE7FB, fgLight: 0x1F4FA8, bgDark: 0x1E2B45, fgDark: 0x9DB8F0),
        TimelineTint(bgLight: 0xE7DFFA, fgLight: 0x5536A6, bgDark: 0x2C2445, fgDark: 0xC1B0F2),
        TimelineTint(bgLight: 0xD6F0E2, fgLight: 0x1D7148, bgDark: 0x17352A, fgDark: 0x8ED6B0),
        TimelineTint(bgLight: 0xD4ECF0, fgLight: 0x196B76, bgDark: 0x15333A, fgDark: 0x8CCFD8),
        TimelineTint(bgLight: 0xF8DDE6, fgLight: 0x9C2F55, bgDark: 0x3D1E2A, fgDark: 0xF0A6BE),
        TimelineTint(bgLight: 0xF6E6C8, fgLight: 0x875500, bgDark: 0x3A2E17, fgDark: 0xE9C27A),
    ]
    static let none = TimelineTint(bgLight: 0xE4E4E8, fgLight: 0x4E4E56, bgDark: 0x26272B, fgDark: 0xB4B5BC)
    /// Een donker icoon zonder kleur (Terminal): iets donkerder grijs dan een licht.
    static let dim = TimelineTint(bgLight: 0xD3D3DA, fgLight: 0x3A3A42, bgDark: 0x34353B, fgDark: 0xC4C5CC)
    /// Groen van "geschreven".
    static let done = Color.dynamic(light: 0x1D7148, dark: 0x8ED6B0)

    init(bgLight: UInt32, fgLight: UInt32, bgDark: UInt32, fgDark: UInt32) {
        self.bgLight = bgLight
        self.fgLight = fgLight
        self.bgDark = bgDark
        self.fgDark = fgDark
    }

    /// Uit de tint van een icoon: `[tint 0…360, verzadiging, helderheid]`, of `[helderheid]` als het icoon geen kleur
    /// heeft. Binnen de familie van het ontwerp (zachte vlakken, inkt in dezelfde tint), met het karakter van het
    /// icoon: een fel icoon blijft feller dan een gedekt.
    init(tone: [Double]) {
        guard tone.count == 3 else {
            self = (tone.first ?? 1) < 0.4 ? Self.dim : Self.none
            return
        }
        let hue = tone[0], saturation = min(max(tone[1], 0.55), 0.9)
        let base = Self.hex(hue: hue, saturation: saturation, brightness: min(max(tone[2], 0.6), 0.95))
        let bgLight = Self.mix(0xFFFFFF, base, 0.24), bgDark = Self.mix(0x1A1B1F, base, 0.24)
        // De inkt moet ook op een invoervlak te lezen zijn: geel en groen zijn lichter dan blauw en hebben dus
        // donkerder inkt nodig.
        var brightness = min(tone[2], 0.62) * 0.95
        var fgLight = Self.hex(hue: hue, saturation: max(saturation, 0.6), brightness: brightness)
        while Self.contrast(fgLight, Self.mix(bgLight, fgLight, Self.inputShare)) < 4.5, brightness > 0.2 {
            brightness -= 0.03
            fgLight = Self.hex(hue: hue, saturation: max(saturation, 0.6), brightness: brightness)
        }
        var share = 0.5
        var fgDark = Self.mix(0xFFFFFF, base, share)
        while Self.contrast(fgDark, Self.mix(bgDark, fgDark, Self.inputShare)) < 4.5, share > 0.1 {
            share -= 0.05
            fgDark = Self.mix(0xFFFFFF, base, share)
        }
        self.init(bgLight: bgLight, fgLight: fgLight, bgDark: bgDark, fgDark: fgDark)
    }

    private static func mix(_ a: UInt32, _ b: UInt32, _ share: Double) -> UInt32 {
        func channel(_ shift: UInt32) -> UInt32 {
            let from = Double((a >> shift) & 0xFF), to = Double((b >> shift) & 0xFF)
            return UInt32((from + (to - from) * share).rounded()) << shift
        }
        return channel(16) | channel(8) | channel(0)
    }

    private static func hex(hue: Double, saturation: Double, brightness: Double) -> UInt32 {
        let sector = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60
        let chroma = brightness * saturation
        let x = chroma * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
        let (r, g, b): (Double, Double, Double) = switch Int(sector) {
        case 0: (chroma, x, 0)
        case 1: (x, chroma, 0)
        case 2: (0, chroma, x)
        case 3: (0, x, chroma)
        case 4: (x, 0, chroma)
        default: (chroma, 0, x)
        }
        let lift = brightness - chroma
        func byte(_ value: Double) -> UInt32 { UInt32((min(max(value + lift, 0), 1) * 255).rounded()) }
        return byte(r) << 16 | byte(g) << 8 | byte(b)
    }

    /// Contrast tussen twee kleuren (WCAG): 1 is gelijk, 21 is zwart op wit.
    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func luminance(_ hex: UInt32) -> Double {
            func channel(_ shift: UInt32) -> Double {
                let value = Double((hex >> shift) & 0xFF) / 255
                return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
        }
        let first = luminance(a), second = luminance(b)
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }
}

/// De kleur van elke app, uit zijn icoon: de overheersende tint (het gemiddelde van de felste beeldpunten rond de
/// meest voorkomende tint; het gewone gemiddelde maakt van een icoon met meer kleuren grijsbruin). Uitrekenen kost per
/// icoon tot 20 ms: buiten de hoofddraad, en bewaard zodat de kleuren er bij het openen meteen zijn. Eén keer per
/// start wordt elk icoon opnieuw bekeken (een app kan een nieuw icoon krijgen).
@MainActor
@Observable
final class TimelineAppTints {
    static let shared = TimelineAppTints()

    /// Telt op als er kleuren bij zijn gekomen of veranderd: de tijdlijn bouwt dan opnieuw op.
    private(set) var revision = 0
    @ObservationIgnored private var tints: [String: TimelineTint] = [:]
    @ObservationIgnored private var stored: [String: [Double]]
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private var waiting: [String] = []
    @ObservationIgnored private var working = false
    private static let key = "timeline.appTints"

    private init() {
        stored = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: [Double]] ?? [:]
        tints = stored.mapValues { TimelineTint(tone: $0) }
    }

    /// De kleur van een app; grijs zolang zijn icoon nog niet bekeken is.
    func tint(_ bundleID: String) -> TimelineTint {
        guard !bundleID.isEmpty else { return .none }
        if asked.insert(bundleID).inserted {
            waiting.append(bundleID)
            work()
        }
        return tints[bundleID] ?? .none
    }

    private func work() {
        guard !working, !waiting.isEmpty else { return }
        working = true
        let ids = waiting
        waiting = []
        Task {
            let found = await Task.detached(priority: .utility) { ids.map { ($0, Self.tone(bundleID: $0)) } }.value
            var changed = false
            // Een app die niet (meer) op deze Mac staat houdt de kleur die hij had (anders grijs).
            for (id, tone) in found {
                guard let tone, stored[id] != tone else { continue }
                stored[id] = tone
                tints[id] = TimelineTint(tone: tone)
                changed = true
            }
            working = false
            if changed {
                UserDefaults.standard.set(stored, forKey: Self.key)
                revision += 1
            }
            work()
        }
    }

    /// De tint van het icoon van een app; nil als de app niet gevonden wordt.
    nonisolated static func tone(bundleID: String) -> [Double]? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        var rect = CGRect(x: 0, y: 0, width: 32, height: 32)
        guard let image = NSWorkspace.shared.icon(forFile: url.path).cgImage(forProposedRect: &rect, context: nil, hints: nil)
        else { return nil }
        return tone(image)
    }

    /// `[tint 0…360, verzadiging, helderheid]` van de overheersende kleur, of `[helderheid]` als er geen kleur in zit.
    nonisolated static func tone(_ image: CGImage) -> [Double] {
        let side = 32
        var data = [UInt8](repeating: 0, count: side * side * 4)
        data.withUnsafeMutableBytes { raw in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        // Per beeldpunt: tint, verzadiging, helderheid, en hoe zwaar hij telt (fel telt het zwaarst).
        var points: [(hue: Double, saturation: Double, brightness: Double, weight: Double)] = []
        var bins = [Double](repeating: 0, count: 36)
        var alpha = 0.0, chroma = 0.0, light = 0.0
        for offset in stride(from: 0, to: data.count, by: 4) {
            let a = Double(data[offset + 3]) / 255
            guard a > 0.5 else { continue }
            let r: Double = min(Double(data[offset]) / 255 / a, 1)
            let g: Double = min(Double(data[offset + 1]) / 255 / a, 1)
            let b: Double = min(Double(data[offset + 2]) / 255 / a, 1)
            let high: Double = max(r, g, b)
            let spread: Double = high - min(r, g, b)
            var hue = 0.0
            if spread > 0 {
                if high == r {
                    hue = ((g - b) / spread).truncatingRemainder(dividingBy: 6)
                } else if high == g {
                    hue = (b - r) / spread + 2
                } else {
                    hue = (r - g) / spread + 4
                }
                hue = (hue * 60 + 360).truncatingRemainder(dividingBy: 360)
            }
            alpha += a
            chroma += spread * a
            light += (0.299 * r + 0.587 * g + 0.114 * b) * a
            let weight = spread * spread * a
            bins[Int(hue / 10) % 36] += weight
            points.append((hue, high == 0 ? 0 : spread / high, high, weight))
        }
        guard alpha > 0 else { return [1] }
        // Bijna geen verzadigde beeldpunten: een icoon zonder kleur.
        guard chroma / alpha > 0.07 else { return [light / alpha] }
        // De drukste tint, met zijn buren erbij (een kleur valt zelden precies in één vak van tien graden).
        var top = 0.0, most = -1.0
        for index in 0..<36 {
            let sum: Double = bins[(index + 35) % 36] + bins[index] * 2 + bins[(index + 1) % 36]
            if sum > most {
                most = sum
                top = Double(index) * 10 + 5
            }
        }
        var x = 0.0, y = 0.0, saturation = 0.0, brightness = 0.0, total = 0.0
        for point in points {
            let distance = abs(point.hue - top)
            guard min(distance, 360 - distance) <= 30 else { continue }
            x += cos(point.hue * .pi / 180) * point.weight
            y += sin(point.hue * .pi / 180) * point.weight
            saturation += point.saturation * point.weight
            brightness += point.brightness * point.weight
            total += point.weight
        }
        guard total > 0 else { return [light / alpha] }
        let hue = (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        return [hue, saturation / total, brightness / total]
    }
}
