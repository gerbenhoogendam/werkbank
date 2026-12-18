import QuartzCore
import SwiftUI

/// Een nieuwe afspraak landt in de agenda (Glas): de kaart van de editor komt iets los, de details vervagen, hij
/// kleurt naar de agenda en krimpt met een boogje naar zijn plek, waar de afspraak even een rand in het accent heeft.
/// De blokken in de agenda melden hier waar ze staan.
@MainActor @Observable
final class EventLanding {
    static let shared = EventLanding()

    /// De afspraak die onderweg is: zijn blok staat zolang bleek op zijn plek.
    var flyingKey: String?
    /// Net geland: zijn blok heeft kort een rand.
    var landedKey: String?
    /// De nieuwe afspraak waar de agenda naartoe schuift; `arrivals` telt, zodat twee keer hetzelfde begin ook twee
    /// keer schuift.
    private(set) var arrival: Date?
    private(set) var arrivals = 0
    @ObservationIgnored private var arrivedAt: CFTimeInterval = 0
    /// Waar de blokken staan (`.global`), per sleutel.
    @ObservationIgnored var frames: [String: CGRect] = [:]
    /// Mac: de maandagenda ligt over de weekagenda; dan landt een afspraak op zijn blok in de maandagenda.
    @ObservationIgnored var monthOpen = false
    @ObservationIgnored var monthFrames: [String: CGRect] = [:]

    /// Het blok waar de afspraak op landt.
    func target(_ key: String) -> CGRect? {
        monthOpen ? monthFrames[key] : frames[key]
    }

    static let duur = 0.75
    static let randDuur = 0.45

    static func key(title: String, start: Date) -> String {
        "\(title.trimmingCharacters(in: .whitespacesAndNewlines))|\(Int(start.timeIntervalSinceReferenceDate))"
    }

    static func tijd(_ start: Date, _ end: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "nl_NL")
        formatter.dateFormat = "HH:mm"
        return "\(formatter.string(from: start)) – \(formatter.string(from: end))"
    }

    /// De agenda schuift naar dit begin, zodat de afspraak in beeld landt.
    func arrive(_ start: Date) {
        arrival = start
        arrivedAt = CACurrentMediaTime()
        arrivals += 1
    }

    /// Het uur om naartoe te schuiven; alleen kort na het bewaren (ook voor een raster dat dan net verschijnt).
    var arrivalHour: Int? {
        guard let arrival, CACurrentMediaTime() - arrivedAt < 1 else { return nil }
        return Calendar.current.component(.hour, from: arrival)
    }

    /// Zet de afspraak op "onderweg" en na de landing kort op "geland".
    func track(_ key: String) {
        flyingKey = key
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.duur))
            guard flyingKey == key else { return }
            flyingKey = nil
            landedKey = key
            try? await Task.sleep(for: .seconds(Self.randDuur))
            if landedKey == key { withAnimation(.easeOut(duration: 0.25)) { landedKey = nil } }
        }
    }
}

extension View {
    /// Op een blok in de agenda: meldt zijn plek en toont de landing van een nieuwe afspraak.
    func eventLanding(title: String, start: Date, accent: Color, radius: CGFloat, inMonth: Bool = false) -> some View {
        let key = EventLanding.key(title: title, start: start)
        let landing = EventLanding.shared
        return opacity(landing.flyingKey == key ? 0.35 : 1)
            .overlay {
                if landing.landedKey == key {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(accent, lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
            }
            // Alleen meten zolang deze afspraak onderweg is: een meting per blok kostte bij elk beeld van scrollen,
            // vergroten en wisselen tijd.
            .background {
                if landing.flyingKey == key {
                    Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                        if inMonth { landing.monthFrames[key] = $0 } else { landing.frames[key] = $0 }
                    }
                }
            }
            .onDisappear { if inMonth { landing.monthFrames[key] = nil } else { landing.frames[key] = nil } }
    }
}

/// Het doel van één landing: komt zodra het blok in de agenda staat.
@MainActor @Observable
final class Landingsdoel {
    var rect: CGRect?
}

/// De kaart onderweg, in een doorzichtige laag boven het venster. Onderschept geen invoer.
struct Afspraaklanding: View {
    let stuk: CGImage
    let doel: Landingsdoel
    /// Waar de kaart stond.
    let paneel: CGRect
    let title: String
    let tijd: String
    let kleur: Color
    /// Het vlak onder de tint (wit of het donkere vlak van het thema) en de inkt erop.
    let vlak: Color
    let inkt: Color
    let hoekstraal: CGFloat
    let font: (CGFloat, Font.Weight) -> Font
    let start: CFTimeInterval
    /// Verminder beweging: alleen kort vervagen.
    let rustig: Bool

    private static func zacht(_ u: Double) -> Double {
        let q = max(0, min(1, u))
        return q * q * (3 - 2 * q)
    }

    private static func meng(_ a: CGFloat, _ b: CGFloat, _ m: Double) -> CGFloat { a + (b - a) * m }

    var body: some View {
        TimelineView(.animation) { _ in
            let t = CACurrentMediaTime() - start
            ZStack(alignment: .topLeading) {
                Color.clear
                if rustig {
                    foto(paneel.size, hoekstraal).opacity(max(0, 1 - t / Verzendvlucht.rustigeDuur))
                        .offset(x: paneel.minX, y: paneel.minY)
                } else if t < EventLanding.duur {
                    kaart(t)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transaction { $0.animation = nil }
    }

    private func kaart(_ t: Double) -> some View {
        let los = Self.zacht(t / 0.2)
        let vervaagd = Self.zacht((t - 0.15) / 0.25)
        // Zonder plek in de agenda (andere week, hele dag): de kaart vervaagt waar hij staat.
        let m = doel.rect == nil ? 0 : Self.zacht((t - 0.3) / 0.45)
        let naar = doel.rect ?? paneel
        let size = CGSize(width: Self.meng(paneel.width, naar.width, m), height: Self.meng(paneel.height, naar.height, m))
        let straal = Self.meng(hoekstraal, 8, m)
        let boog = sin(.pi * m)
        let vorm = RoundedRectangle(cornerRadius: straal, style: .continuous)
        let rand = Self.meng(20, 7, m)
        return ZStack(alignment: .topLeading) {
            vorm.fill(vlak).overlay(vorm.fill(kleur.opacity(0.18)))
                .overlay(alignment: .leading) {
                    Capsule().fill(kleur).frame(width: 3).padding(.vertical, min(6, size.height / 4)).padding(.leading, 4)
                }
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(font(Self.meng(17, 11, m), .semibold)).foregroundStyle(inkt).lineLimit(1)
                        Text(tijd).font(font(Self.meng(12, 9.5, m), .regular)).foregroundStyle(inkt.opacity(0.7))
                            .lineLimit(1)
                    }
                    .padding(.leading, rand + 6)
                    .padding(.top, rand)
                }
                .opacity(vervaagd)
            foto(size, straal).opacity(1 - vervaagd)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(vorm)
        .shadow(color: .black.opacity(0.16 * (1 - m) + 0.06), radius: Self.meng(18, 4, m), y: Self.meng(10, 2, m))
        .rotationEffect(.degrees(-1.2 * los * (1 - m) + 2 * boog))
        .offset(x: Self.meng(paneel.minX, naar.minX, m),
                y: Self.meng(paneel.minY, naar.minY, m) - 6 * los * (1 - m) - 26 * boog)
        .opacity(doel.rect == nil ? 1 - Self.zacht((t - 0.3) / 0.2) : 1)
    }

    private func foto(_ size: CGSize, _ straal: CGFloat) -> some View {
        Image(decorative: stuk, scale: 1)
            .resizable()
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: straal, style: .continuous))
    }
}
