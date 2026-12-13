import SwiftUI

// GlassTabs en GlassLens van Liquid Glass UI (MIT): de keuze is een vlak wit pilletje; bij wisselen wordt het een
// heldere lens die opzwelt (breedte +12 %, hoogte +35 %), de opties eronder buigt en vergroot, en weer neerslaat.

final class GlassLensMotion: ObservableObject {
    @Published var running = false
    var x = GlassSpring(), w = GlassSpring(), press = GlassSpring()
    var placed = false
    var pressed = false
    var traveling = false
    var target: CGRect = .zero
    let flash = GlassMotion()
    private var last: Date?
    private var asleep = false

    func wake() {
        if !running { running = true }
        asleep = false
    }

    func place(_ box: CGRect, animated: Bool) {
        target = box
        if !placed || !animated {
            x = GlassSpring(box.midX)
            w = GlassSpring(box.width)
            placed = true
        }
        wake()
    }

    func advance(_ date: Date) {
        let dt = last.map { min(date.timeIntervalSince($0), 1.0 / 30) } ?? 1.0 / 60
        last = date
        guard dt > 0, placed else { return }
        var moving = false
        moving = x.step(to: target.midX, Glass.slide, dt) || moving
        moving = w.step(to: target.width, Glass.slide, dt) || moving
        let was = traveling
        traveling = abs(x.x - target.midX) > target.width * 0.06
        if was && !traveling && !pressed { landed() }
        moving = press.step(to: pressed || traveling ? 1 : 0, Glass.press, dt) || moving
        // Het licht van het landen (GLOW `select`, kort).
        let g = flash.glowTune
        let lit = flash.hold > 0
        flash.hold = max(0, flash.hold - dt)
        let a = flash.glow.step(to: lit ? flash.level : 0, (lit ? g.rise : g.fade, 1), dt)
        let b = flash.spread.step(to: lit || flash.glow.x > 0.004 ? 1 : 0, (g.spreadSpeed, 1), dt)
        moving = moving || lit || a || (b && flash.glow.x > 0.004) || pressed
        if !moving && !asleep {
            asleep = true
            DispatchQueue.main.async { [weak self] in
                guard let self, self.asleep else { return }
                self.running = false
            }
        }
    }

    private func landed() {
        flash.glowTune = Glass.GlowTune(amount: 3.55, stack: 3, reach: 1.6, spread: 1.2, hold: 0.05, rise: 90, fade: 11, spreadSpeed: 10)
        if flash.glow.x < 0.08 { flash.spread = GlassSpring() }
        flash.level = min(max(flash.glow.x, 0) + 0.45, 3)
        flash.hold = flash.glowTune.hold
    }
}

enum GlassTabsSize {
    case sm, md, lg
    var height: CGFloat { switch self { case .sm: 28; case .md: 32; case .lg: 40 } }
    var padding: CGFloat { switch self { case .sm: 12; case .md: 14; case .lg: 16 } }
    var font: CGFloat { switch self { case .sm: 12; case .md: 13; case .lg: 14 } }
}

struct GlassTabs<Value: Hashable>: View {
    var options: [(value: Value, label: String)]
    @Binding var selection: Value
    var size: GlassTabsSize = .md

    @StateObject private var lens = GlassLensMotion()
    @State private var boxes: [Value: CGRect] = [:]
    @State private var frame: CGRect = .zero
    @Environment(\.colorScheme) private var scheme

    private let optionUnits = 80.0
    private let optics = 80.0 * 1.35 / 120

    var body: some View {
        let palette = GlassPalette(dark: scheme == .dark)
        TimelineView(.animation(minimumInterval: nil, paused: !lens.running)) { timeline in
            let _ = lens.advance(timeline.date)
            let moving = lens.press.x > 0.002 || lens.traveling
            labels(palette: palette, color: { selected in
                selected && !moving ? palette.text : palette.muted
            })
            .overlay(alignment: .topLeading) {
                if lens.placed {
                    ZStack(alignment: .topLeading) { lensGlass(palette: palette) }
                        .frame(width: 0, height: 0, alignment: .topLeading)
                }
            }
            .padding(4)
            .background(Capsule().fill(palette.well))
        }
        .coordinateSpace(name: "glassTabs")
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(GlassSpace.stage)) }) { frame = $0 }
        .onPreferenceChange(GlassTabBoxes.self) { found in
            boxes = found.reduce(into: [:]) { $0[$1.key as! Value] = $1.value }
            if let box = boxes[selection] { lens.place(box, animated: lens.placed) }
        }
        .onChange(of: selection) { _, new in
            if let box = boxes[new] { lens.place(box, animated: true) }
        }
    }

    private func labels(palette: GlassPalette, color: @escaping (Bool) -> Color) -> some View {
        HStack(spacing: 4) {
            ForEach(options.indices, id: \.self) { i in
                let o = options[i]
                Text(o.label)
                    .font(.geist(size.font, .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, size.padding)
                    .frame(height: size.height)
                    .foregroundStyle(color(o.value == selection))
                    .contentShape(Capsule())
                    .background {
                        GeometryReader { g in
                            Color.clear.preference(key: GlassTabBoxes.self,
                                                   value: [AnyHashable(o.value): g.frame(in: .named("glassTabs"))])
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { _ in
                                if !lens.pressed && o.value == selection {
                                    lens.pressed = true
                                    lens.wake()
                                }
                            }
                            .onEnded { _ in
                                lens.pressed = false
                                if o.value != selection { selection = o.value }
                                lens.wake()
                            }
                    )
            }
        }
    }

    /// De lens: een canvas over de opties heen; wat eronder ligt (goot en opties) tekent hij zelf na en buigt hij.
    @ViewBuilder
    private func lensGlass(palette: GlassPalette) -> some View {
        let p = Glass.clamp(lens.press.x, -0.12, 1.15)
        let mh = Double(size.height)
        let hx = (lens.w.x / 2) * (1 + 0.12 * p)
        let hy = (mh / 2) * (1 + 0.35 * p)
        // Het canvas ligt over de hele rij, met ruimte voor de zwelling en de schaduw.
        let rowW = Double(boxes.values.map(\.maxX).max() ?? 0)
        let padX = 16.0, padTop = (mh * 0.3 + 6).rounded(), padBottom = (mh * 1.1 + 8).rounded()
        let canvasSize = CGSize(width: rowW + 2 * padX, height: mh + padTop + padBottom)
        let origin = CGPoint(x: frame.minX + 4 - padX, y: frame.minY + 4 - padTop)
        GlassCanvas(look: lensLook(hx: hx, hy: hy), size: CGSize(width: rowW, height: mh), padX: padX, padTop: padTop,
                    padBottom: padBottom, center: CGPoint(x: padX + lens.x.x, y: padTop + mh / 2)) {
            ZStack(alignment: .topLeading) {
                GlassStageBackdrop(origin: origin, size: canvasSize)
                Capsule().fill(palette.well)
                    .frame(width: rowW + 8, height: mh + 8)
                    .offset(x: padX - 4, y: padTop - 4)
                labels(palette: palette, color: { _ in palette.text })
                    .offset(x: padX, y: padTop)
            }
            .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
        }
        .offset(x: -padX, y: -padTop)
        // Voorlaag: de opties in de kleur van de keuze, op de lens geknipt; vervaagt als de lens helder wordt.
        labels(palette: palette, color: { _ in palette.text })
            .mask(alignment: .topLeading) {
                Capsule()
                    .frame(width: hx * 2, height: hy * 2)
                    .offset(x: lens.x.x - hx, y: mh / 2 - hy)
            }
            .opacity(1 - Glass.clamp(lens.press.x))
            .allowsHitTesting(false)
    }

    private func lensLook(hx: Double, hy: Double) -> GlassLook {
        let pc = Glass.clamp(lens.press.x)
        let frost = 1 - pc
        let mh = Double(size.height)
        let highlight = scheme == .dark ? GlassPalette.rgb(0x404040) : SIMD3<Double>(1, 1, 1)
        var look = GlassLook(height: mh, hx: hx, hy: hy)
        look.optics = .init(unit: mh / optionUnits, bevel: Glass.lerp(optionUnits * 0.42, 62 * optics, pc),
                            refract: Glass.lerp(6, 37, pc) * optics * Glass.lerp(0.06, 1, pc),
                            magnify: 0.12 * pc, dispersion: 0.12 * pc,
                            blurCenter: Glass.lerp(0.35, 4, frost), blurEdge: Glass.lerp(2.2, 4, frost), frost: frost,
                            shadow: 0.12 * Glass.lerp(0.55, 1, pc), shadowSoft: 34 * optics * Glass.lerp(0.6, 1, pc),
                            shadowOffset: 22 * optics * Glass.lerp(0.5, 1, pc), strength: pc, color: highlight)
        if lens.flash.glow.x > 0.004 {
            let g = lens.flash.glowTune
            look.glow = (0, 0, mh * (g.reach + g.spread * Glass.clamp(lens.flash.spread.x)), lens.flash.glow.x * g.amount)
        }
        return look
    }
}

private struct GlassTabBoxes: PreferenceKey {
    static let defaultValue: [AnyHashable: CGRect] = [:]
    static func reduce(value: inout [AnyHashable: CGRect], nextValue: () -> [AnyHashable: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}
