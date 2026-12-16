import AppKit
import QuartzCore
import SwiftUI

/// Glas: een bewaard contactkaartje wipt op, staat even stil en zakt recht omlaag door een denkbeeldig wateroppervlak
/// onderin het venster; waar de onderrand het oppervlak raakt loopt een brede, lage rimpel door wat eronder ligt
/// (`watergolf`). Maten bij een venster van 1320 × 828, naar het echte venster geschaald. Alles in de coördinaten
/// van de kaartlaag (het venster), y omlaag.
struct Waterlanding {
    static let wip = 0.22, stil = 0.36, val = 0.39, golfDuur = 0.80

    /// De kaart zoals hij stond, het oppervlak, de valafstand en de schaal.
    let kaart: CGRect
    let oppervlak: CGFloat
    let afstand: CGFloat
    let k: CGFloat
    /// Eerste contact van de onderrand met het oppervlak (s), gemeten met de echte kaarthoogte.
    let contact: Double
    let start: CFTimeInterval
    /// Wat rond het contactpunt lag (vastgelegd vóór de val) en waar dat staat.
    let ondergrond: CGImage?
    let plek: CGRect

    var centrum: CGPoint { CGPoint(x: kaart.midX, y: oppervlak) }
    var stralen: CGSize { CGSize(width: 300 * k, height: 60 * k) }
    var einde: Double { max(Self.stil + Self.val, contact + Self.golfDuur) }

    static func s5(_ q: Double) -> Double {
        let q = max(0, min(1, q))
        return q * q * q * (q * (q * 6 - 15) + 10)
    }

    /// De verschuiving van de kaart na `t` seconden.
    func dy(_ t: Double) -> CGFloat {
        -38 * k * Self.s5(t / Self.wip) + afstand * Self.s5((t - Self.stil) / Self.val)
    }

    init?(kaart: CGRect, in maat: CGSize, start: CFTimeInterval, opname: (CGRect) -> CGImage?) {
        guard maat.width > 200, maat.height > 200, kaart.width > 1 else { return nil }
        k = max(0.6, min(1.4, min(maat.width / 1320, maat.height / 828)))
        self.kaart = kaart
        // Het oppervlak vlak boven de onderrand (onder de panelen; een deel van de rimpel valt eronder weg, op verzoek
        // van de eigenaar), altijd onder de kaart (ook na de wip) en in het venster.
        oppervlak = min(max(maat.height - 22 * k, kaart.maxY + 12 * k), maat.height - 4)
        // Ver genoeg dat de hele kaart erdoor is voor de val eindigt.
        afstand = max(640 * maat.height / 828, oppervlak - kaart.minY + 40 * k)
        var t = Self.stil
        let geraakt: (Double) -> Bool = { [kaart, oppervlak, afstand, k] t in
            kaart.maxY - 38 * k * Self.s5(t / Self.wip) + afstand * Self.s5((t - Self.stil) / Self.val) >= oppervlak
        }
        while t < Self.stil + Self.val, !geraakt(t) { t += 0.001 }
        contact = t
        self.start = start
        let r = CGSize(width: 300 * k, height: 60 * k)
        let marge = 14 * k
        plek = CGRect(x: kaart.midX - r.width - marge, y: oppervlak - r.height - marge,
                      width: (r.width + marge) * 2, height: (r.height + marge) * 2)
            .intersection(CGRect(origin: .zero, size: maat)).integral
        ondergrond = plek.isEmpty ? nil : opname(plek)
    }
}

/// De golf en de lichtbogen; de kaart zelf tekent `ContactCardOverlay` met `dy` en het masker.
struct Watergolf: View {
    let landing: Waterlanding
    let t: Double

    var body: some View {
        let u = (t - landing.contact) / Waterlanding.golfDuur
        if u > 0, u < 1 {
            ZStack(alignment: .topLeading) {
                if let beeld = landing.ondergrond { vervormd(beeld, u) }
                bogen(u)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
        }
    }

    private func vervormd(_ beeld: CGImage, _ u: Double) -> some View {
        let plek = landing.plek
        let midden = CGPoint(x: landing.centrum.x - plek.minX, y: landing.centrum.y - plek.minY)
        let r = landing.stralen
        // Waar de kaart stond toen de ondergrond werd vastgelegd, laat de opname weg (anders een tweede kaart).
        let kaart = landing.kaart.offsetBy(dx: -plek.minX, dy: -plek.minY)
        return Image(decorative: beeld, scale: NSScreen.main?.backingScaleFactor ?? 2)
            .resizable()
            .frame(width: plek.width, height: plek.height)
            .distortionEffect(ShaderLibrary.watergolf(.float2(midden), .float2(r), .float2(12 * landing.k, 5 * landing.k),
                                                      .float(Float(u))),
                              maxSampleOffset: CGSize(width: 14 * landing.k, height: 6 * landing.k))
            .mask {
                Path { p in
                    p.addRect(CGRect(origin: .zero, size: plek.size))
                    p.addRect(kaart)
                }
                .fill(style: FillStyle(eoFill: true))
            }
            .offset(x: plek.minX, y: plek.minY)
    }

    /// Twee dunne, zachte lichtbogen op het golffront; de tweede zwakker en iets erachter.
    private func bogen(_ u: Double) -> some View {
        let front = 1 - pow(1 - u, 1.65)
        let sterkte = Waterlanding.s5(u / 0.08) * (1 - Waterlanding.s5((u - 0.35) / 0.65))
        let r = landing.stralen
        return ZStack {
            ForEach(0..<2, id: \.self) { i in
                let f = max(0.01, front - Double(i) * 0.14)
                Ellipse()
                    .stroke(Color.white.opacity((i == 0 ? 0.34 : 0.16) * sterkte), lineWidth: 1.1)
                    .frame(width: r.width * 2 * f, height: r.height * 2 * f)
                    .blur(radius: 0.8)
            }
        }
        .frame(width: r.width * 2, height: r.height * 2)
        .position(landing.centrum)
    }
}

/// Het NSView van de kaartlaag, om een stuk van het venster vast te leggen.
struct WaterProbe: NSViewRepresentable {
    let source: FlightSource
    func makeNSView(context: Context) -> NSView { let v = Probe(); source.view = v; return v }
    func updateNSView(_ view: NSView, context: Context) { source.view = view }
    private final class Probe: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    /// `rect` in de coördinaten van de laag (y omlaag) als afbeelding van het venster.
    @MainActor static func image(_ rect: CGRect, from view: NSView?) -> CGImage? {
        guard let view, let window = view.window else { return nil }
        let local = view.isFlipped ? rect
            : CGRect(x: rect.minX, y: view.bounds.height - rect.maxY, width: rect.width, height: rect.height)
        return DuoWindowFold.image(of: window, screenRect: window.convertToScreen(view.convert(local, to: nil)).integral)
    }
}
