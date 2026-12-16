import SwiftUI

/// Een mail gaat uit de lijst (Glas, ontwerp "Archiveren uit de lijst" op Werkbank iOS): de letters zakken naar binnen
/// weg in het kader van hun eigen regel, plopje, even niets, dan schieten de regels eronder snel omhoog en deukt de
/// regel erboven in waar hij geraakt wordt, en veert terug. Mac: `MailModeStore.remove`, `PoofForEach`; iPhone: `MailHome`.
@MainActor
enum ListRemoval {
    /// Zo lang zakken de letters weg.
    static let sinkTime = 0.22

    /// `start` zet de regels op wegzakken, `remove` haalt ze uit de lijst (met de veer), `dent` deukt de regel erboven.
    static func run(plop: () -> Void, start: () -> Void, remove: () -> Void, dent: (Bool) -> Void) async {
        start()
        try? await Task.sleep(for: .seconds(sinkTime))
        plop()
        try? await Task.sleep(for: .milliseconds(80))
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { remove() }
        // Net voor de regels eronder aankomen: de klap.
        try? await Task.sleep(for: .milliseconds(110))
        withAnimation(.easeOut(duration: 0.07)) { dent(true) }
        try? await Task.sleep(for: .milliseconds(70))
        withAnimation(.spring(response: 0.36, dampingFraction: 0.4)) { dent(false) }
    }
}

/// De inhoud van een regel zakt in smalle stroken, links eerst, achterover kantelend weg in het kader van de regel; er
/// blijft een kuiltje over.
struct SinkAwayEffect: ViewModifier {
    let active: Bool
    /// Op de Mac staan in een regel AppKit-onderdelen die SwiftUI niet in stroken kan tekenen: daar valt een opname van
    /// het venster op die plek (`WaterDrop`). Zonder (iPhone) zakt de inhoud zelf.
    @MainActor static var snapshot: ((CGRect) -> Image?)?
    @State private var frame: CGRect = .zero
    @State private var image: Image?

    func body(content: Content) -> some View {
        let hidden = active && (image != nil || Self.snapshot == nil)
        content
            .opacity(hidden ? 0 : 1)
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame = $0 }
            .onChange(of: active) { _, now in
                // Vastleggen zolang de regel nog zichtbaar is.
                image = now ? Self.snapshot?(frame) : nil
            }
            .overlay {
                if hidden {
                    Group {
                        if let image {
                            SinkStrips(content: image.resizable())
                        } else {
                            SinkStrips(content: content)
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
    }
}

private struct SinkStrips<Content: View>: View {
    let content: Content
    @State private var start = Date.now
    private static var count: Int { 14 }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let w = size.width / CGFloat(Self.count)
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSince(start) / ListRemoval.sinkTime
                ZStack(alignment: .topLeading) {
                    // Het kuiltje: wat donkerder, met schaduw van de bovenrand.
                    Rectangle().fill(Color.black.opacity(0.035 * min(1, t * 2)))
                    LinearGradient(colors: [.black.opacity(0.14 * min(1, t * 2)), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 12)
                    ForEach(0..<Self.count, id: \.self) { i in
                        let p = Self.progress(i, t)
                        content
                            .frame(width: size.width, height: size.height)
                            .mask(alignment: .topLeading) {
                                Rectangle().frame(width: w + 1).offset(x: CGFloat(i) * w)
                            }
                            .rotation3DEffect(.degrees(70 * p), axis: (x: 1, y: 0, z: 0),
                                              anchor: .bottom, perspective: 0.5)
                            .scaleEffect(1 - 0.42 * p, anchor: UnitPoint(x: (CGFloat(i) + 0.5) / CGFloat(Self.count), y: 1))
                            .offset(y: p * p * size.height * 0.62)
                            .blur(radius: 1.6 * p)
                            .opacity(1 - p)
                    }
                }
            }
        }
        .clipped()
    }

    /// 0 tot 1 per strook: links begint eerst, met een klein vast verschil zodat het niet als een gordijn valt.
    private static func progress(_ i: Int, _ t: Double) -> Double {
        let jitter = abs((sin(Double(i) * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1)) * 0.12
        let p = t * 1.45 - Double(i) / Double(count) * 0.45 + jitter - 0.06
        return min(1, max(0, p))
    }
}

/// De regel boven de verdwenen mail: even stevig ingedrukt (de inhoud mee) waar hij geraakt wordt.
struct DentEffect: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(x: active ? 1.015 : 1, y: active ? 0.88 : 1, anchor: .top)
            .overlay(alignment: .bottom) {
                Ellipse()
                    .fill(RadialGradient(colors: [.black.opacity(0.14), .clear], center: .bottom,
                                         startRadius: 0, endRadius: 60))
                    .frame(height: 16)
                    .padding(.horizontal, 60)
                    .opacity(active ? 1 : 0)
                    .allowsHitTesting(false)
            }
    }
}
