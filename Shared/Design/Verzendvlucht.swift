import QuartzCore
import SwiftUI

/// De beweging na versturen in Glas (1,28 s): het vlak kantelt 70° met de bovenrand van je af (0–350 ms), schiet
/// meteen de diepte in tot het verdwijnpunt (350–530 ms, zonder pauze ertussen: de eigenaar, 18 dec) en daar loopt
/// één drukgolf door wat eronder ligt. Alles volgt uit de verstreken tijd in seconden; afstanden in punten, y omlaag.
struct Verzendpad {
    static let duur = 1.280
    static let inslag = 0.530
    let hoek, schaal, dekking, golf: Double

    private static func knip(_ u: Double) -> Double { max(0, min(1, u)) }

    init(_ t: Double) {
        let p = Self.knip(t / 0.350)
        let h = 1 - pow(1 - p, 3) * (1 + 3 * p)
        hoek = h * .pi * 70 / 180
        let u = t >= Self.inslag ? 1.0 : Self.knip((t - 0.350) / 0.180)
        schaal = (1 - 0.055 * h) * (1 - pow(u, 3.2))
        let q = Self.knip((t - 0.518) / 0.012)
        dekking = 1 - q * q * (3 - 2 * q)
        golf = t >= Self.duur ? 1.0 : Self.knip((t - Self.inslag) / 0.750)
    }

    /// Projectie van een vlak met lokale oorsprong linksboven naar het verdwijnpunt `c` (lokaal); de camera staat op
    /// 2,45 maal de hoogte. Eerst deze matrix, dan het vlak op zijn plek zetten.
    func matrix(maat: CGSize, doel c: CGPoint) -> CATransform3D {
        guard maat.height > 0 else { return CATransform3DIdentity }
        let m = maat.height * 0.5
        let b = schaal * sin(hoek) / (maat.height * 2.45)
        let z = cos(hoek)
        var a = CATransform3DIdentity
        a.m11 = schaal
        a.m21 = -c.x * b
        a.m22 = schaal * z - c.y * b
        a.m24 = -b
        a.m41 = c.x * (1 + b * m - schaal)
        a.m42 = c.y * (1 + b * m - schaal) + schaal * m * (1 - z)
        a.m44 = 1 + b * m
        return a
    }
}

/// De beelden van één vlucht: het vlak dat vertrekt en (vanaf de inslag) wat er rond het verdwijnpunt onder ligt.
@MainActor @Observable
final class Verzendbeelden {
    let stuk: CGImage
    var plek: CGImage?

    init(stuk: CGImage) {
        self.stuk = stuk
    }
}

/// Eén vlucht, in een doorzichtige laag boven het venster (Mac: `SendFlight`, iPhone: `PhSendFlight`). Onderschept
/// geen invoer.
struct Verzendvlucht: View {
    let beelden: Verzendbeelden
    /// Waar het vlak stond.
    let paneel: CGRect
    /// Het stuk rond het verdwijnpunt waar de golf doorheen loopt.
    let plek: CGRect
    let centrum: CGPoint
    let straal: CGFloat
    let hoekstraal: CGFloat
    /// `CACurrentMediaTime()` bij het begin: de beweging hangt niet af van het aantal beelden per seconde.
    let start: CFTimeInterval
    /// Verminder beweging: alleen kort vervagen.
    let rustig: Bool

    static let rustigeDuur = 0.12

    var body: some View {
        TimelineView(.animation) { _ in
            let t = CACurrentMediaTime() - start
            ZStack(alignment: .topLeading) {
                Color.clear
                if rustig {
                    vlak(Verzendpad(0)).opacity(max(0, 1 - t / Self.rustigeDuur))
                } else {
                    let p = Verzendpad(t)
                    if let onder = beelden.plek, p.golf > 0, p.golf < 1 { golf(onder, p.golf) }
                    if p.dekking > 0, p.schaal > 0.0001 {
                        // Tijdens de vlucht vier tijdmonsters over 8 ms (bewegingsonscherpte); stilstaand één.
                        let monsters = t > 0.35 ? 4 : 1
                        ForEach(0..<monsters, id: \.self) { index in
                            vlak(Verzendpad(t - Double(index) * 0.002)).opacity(p.dekking / Double(index + 1))
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transaction { $0.animation = nil }
    }

    private func vlak(_ p: Verzendpad) -> some View {
        let doel = CGPoint(x: centrum.x - paneel.minX, y: centrum.y - paneel.minY)
        return Image(decorative: beelden.stuk, scale: 1)
            .resizable()
            .frame(width: paneel.width, height: paneel.height)
            .clipShape(RoundedRectangle(cornerRadius: hoekstraal, style: .continuous))
            .shadow(color: .black.opacity((0.045 + 0.23 * sin(p.hoek)) * p.schaal), radius: 19, y: 14)
            .projectionEffect(ProjectionTransform(p.matrix(maat: paneel.size, doel: doel)))
            .offset(x: paneel.minX, y: paneel.minY)
    }

    private func golf(_ onder: CGImage, _ voortgang: Double) -> some View {
        let midden = CGPoint(x: centrum.x - plek.minX, y: centrum.y - plek.minY)
        return Image(decorative: onder, scale: 1)
            .resizable()
            .frame(width: plek.width, height: plek.height)
            .distortionEffect(ShaderLibrary.verzendgolf(.float2(midden), .float(Float(straal)), .float(Float(voortgang))),
                              maxSampleOffset: CGSize(width: 24, height: 24))
            .offset(x: plek.minX, y: plek.minY)
    }

    /// Het verdwijnpunt en de straal van de golf in een venster van `maat`: midden, op een derde van de hoogte.
    static func doel(in maat: CGSize) -> (centrum: CGPoint, straal: CGFloat) {
        (CGPoint(x: maat.width / 2, y: maat.height / 3), min(maat.width, maat.height) * 300 / 828)
    }
}
