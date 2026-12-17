import SwiftUI

/// Een mail gaat uit de lijst (Glas, ontwerp "Archiveren uit de lijst" op Werkbank iOS): de letters zakken naar binnen
/// weg in het kader van hun eigen regel, plopje, even niets, dan schieten de regels eronder snel omhoog en deukt de
/// regel erboven in waar hij geraakt wordt, en veert terug. Mac: `MailModeStore.remove`, `PoofForEach`; iPhone: `MailHome`.
@MainActor
enum ListRemoval {
    /// Zo lang zakken de letters weg (de eigenaar wil ze zien vallen, 17 dec: was 0,22 s).
    static let sinkTime = 0.55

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

/// De inhoud van een regel valt in smalle stroken (ongeveer een letter breed), links eerst en elk op zijn eigen moment,
/// als hagelslag naar binnen: achterover kantelend zakken ze achter de onderrand van hun eigen regel weg. Er blijft een
/// kuiltje over.
struct SinkAwayEffect: ViewModifier {
    let active: Bool
    /// Op de Mac staan in een regel AppKit-onderdelen die SwiftUI niet in stroken kan tekenen: daar valt een opname van
    /// het venster op die plek (`WaterDrop`). Zonder (iPhone) zakt de inhoud zelf.
    /// Async: de opname gebeurt buiten de hoofdthread; tot ze er is blijft de regel gewoon staan.
    @MainActor static var snapshot: ((CGRect) async -> Image?)?
    /// Het kader van de regel, in een doosje: scrollen schrijft het bij elke stap, zonder dat de regel opnieuw tekent.
    @State private var frame = FrameBox()
    @State private var image: Image?

    final class FrameBox { var rect: CGRect = .zero }

    func body(content: Content) -> some View {
        let hidden = active && (image != nil || Self.snapshot == nil)
        content
            .opacity(hidden ? 0 : 1)
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame.rect = $0 }
            .onChange(of: active) { _, now in
                // Vastleggen zolang de regel nog zichtbaar is.
                guard now, let snapshot = Self.snapshot else { image = nil; return }
                let rect = frame.rect
                Task { image = await snapshot(rect) }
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

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            // Ongeveer een letter breed; niet meer dan 40 (elke strook is een kopie van de regel).
            let count = min(40, max(14, Int(size.width / 12)))
            let w = size.width / CGFloat(count)
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSince(start) / ListRemoval.sinkTime
                ZStack(alignment: .topLeading) {
                    // Het kuiltje: wat donkerder, met schaduw van de bovenrand.
                    Rectangle().fill(Color.black.opacity(0.035 * min(1, t * 2)))
                    LinearGradient(colors: [.black.opacity(0.14 * min(1, t * 2)), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 12)
                    ForEach(0..<count, id: \.self) { i in
                        let p = Self.progress(i, count, t)
                        content
                            .frame(width: size.width, height: size.height)
                            .mask(alignment: .topLeading) {
                                Rectangle().frame(width: w + 1).offset(x: CGFloat(i) * w)
                            }
                            .rotation3DEffect(.degrees(75 * p), axis: (x: 1, y: 0, z: 0),
                                              anchor: .bottom, perspective: 0.5)
                            .scaleEffect(1 - 0.3 * p, anchor: UnitPoint(x: (CGFloat(i) + 0.5) / CGFloat(count), y: 1))
                            // Vallen (versnellend) tot achter de onderrand; pas op het laatst weg.
                            .offset(y: p * p * size.height * 0.95)
                            .opacity(1 - max(0, p - 0.55) / 0.45)
                    }
                }
            }
        }
        .clipped()
    }

    /// 0 tot 1 per strook: links begint eerst, en elke strook heeft een eigen vast verschil, zodat ze los vallen (als
    /// hagelslag) en niet als een gordijn.
    private static func progress(_ i: Int, _ count: Int, _ t: Double) -> Double {
        let jitter = abs((sin(Double(i) * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1)) * 0.3
        let p = t * 1.8 - Double(i) / Double(count) * 0.5 - jitter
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
                // Alleen tijdens het indeuken: niet in elke regel van elke lijst een onzichtbaar verloop.
                if active {
                    Ellipse()
                        .fill(RadialGradient(colors: [.black.opacity(0.14), .clear], center: .bottom,
                                             startRadius: 0, endRadius: 60))
                        .frame(height: 16)
                        .padding(.horizontal, 60)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
    }
}
