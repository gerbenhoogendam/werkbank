import SwiftUI

// Switch, Checkbox en Badge van Liquid Glass UI (MIT), naar controls/Switch.tsx, controls/Checkbox.tsx en
// glass/physics.ts (`pressedLens`): een vlakke knop of kap in rust die bij indrukken een heldere lens wordt.

/// Twee veren (stand en druk) per frame gestapt; slaapt als ze stilstaan.
final class GlassPair: ObservableObject {
    @Published var running = false
    var pos = GlassSpring(), press = GlassSpring()
    var pressed = false
    private var last: Date?
    private var asleep = false

    init(on: Bool = false) { pos = GlassSpring(on ? 1 : 0) }

    func wake() {
        if !running { running = true }
        asleep = false
    }

    func advance(_ date: Date, step: (inout GlassSpring, inout GlassSpring, Bool, Double) -> Bool) {
        let dt = last.map { min(date.timeIntervalSince($0), 1.0 / 30) } ?? 1.0 / 60
        last = date
        guard dt > 0 else { return }
        let moving = step(&pos, &press, pressed, dt) || pressed
        if !moving && !asleep {
            asleep = true
            DispatchQueue.main.async { [weak self] in
                guard let self, self.asleep else { return }
                self.running = false
            }
        }
    }
}

/// `pressedLens` uit physics.ts: van een kleine pil in rust naar de grote lens onder een druk. Lengtes in
/// ontwerpeenheden; `k` schaalt de optiek van de slider (ontworpen voor een lens van 120).
private func pressedLens(_ press: Double, rest: CGSize, lens: CGSize, frostAtRest: Double, k: Double,
                         refraction: Double? = nil, restRefraction: Double? = nil, unit: Double,
                         color: SIMD3<Double>) -> (hx: Double, hy: Double, optics: GlassLook.Optics) {
    let p = Glass.clamp(press, -0.12, 1.15), pc = Glass.clamp(press)
    let hx = Glass.lerp(rest.width / 2, lens.width / 2, p)
    let hy = Glass.lerp(rest.height / 2, lens.height / 2, p)
    let frost = frostAtRest * (1 - pc), clear = 1 - frost
    let refr = refraction ?? 37 * k
    let restRefr = restRefraction ?? 6 * k
    let o = GlassLook.Optics(
        unit: unit, bevel: max(Glass.lerp(rest.height * 0.42, 62 * k, pc), 2),
        refract: Glass.lerp(restRefr, refr, pc) * Glass.lerp(0.06, 1, clear),
        magnify: 0, dispersion: 0.12 * clear,
        blurCenter: Glass.lerp(0.35, 4, frost), blurEdge: Glass.lerp(2.2, 4, frost), frost: frost,
        shadow: 0.12 * Glass.lerp(0.55, 1, pc) * clear, shadowSoft: 34 * k * Glass.lerp(0.6, 1, pc),
        shadowOffset: 22 * k * Glass.lerp(0.5, 1, pc), color: color,
        light: (0.55 * Glass.lerp(0.04, 1, clear), 0.08 * clear, 0.1 * clear, 0.3 * clear))
    return (hx, hy, o)
}

private extension GlassPalette {
    /// tokens.ts: de baan van een schakelaar en het verzonken vak van een vinkje.
    var track: Color { dark ? Color(glassHex: 0x34353B) : Color(glassHex: 0xC6C5C9) }
    var recess: Color { dark ? .white.opacity(0.06) : .black.opacity(0.055) }
    /// Het accent van het thema (in Glas oranje).
    static var accent: Color { ThingsColor.accent }
}

struct GlassSwitch: View {
    @Binding var isOn: Bool
    /// sm 22, md 28, lg 36.
    var height: CGFloat = 28

    @StateObject private var m: GlassPair

    init(isOn: Binding<Bool>, height: CGFloat = 28) {
        _isOn = isOn
        self.height = height
        _m = StateObject(wrappedValue: GlassPair(on: isOn.wrappedValue))
    }
    @State private var frame: CGRect = .zero
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled

    // Ontwerpeenheden: een baan van 137 × 60 met een matte knop van 81 × 51.
    private let track = CGSize(width: 137, height: 60)
    private let knob = CGSize(width: 81, height: 51)
    private let margin = (x: 60.0, top: 50.0, bottom: 130.0)

    var body: some View {
        let palette = GlassPalette(dark: scheme == .dark)
        let u = height / track.height
        let w = track.width * u
        TimelineView(.animation(minimumInterval: nil, paused: !m.running)) { timeline in
            let _ = m.advance(timeline.date) { pos, press, pressed, dt in
                let target = isOn ? 1.0 : 0
                let travelling = abs(pos.x - target) > 0.08
                let a = pos.step(to: target, (15, 0.7), dt)
                let b = press.step(to: pressed || travelling ? 1 : 0, Glass.press, dt)
                return a || b
            }
            trackView(palette: palette, u: u, w: w)
                .overlay(alignment: .topLeading) { knobGlass(palette: palette, u: u, w: w) }
        }
        .frame(width: w, height: height)
        .contentShape(Capsule())
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(GlassSpace.stage)) }) { frame = $0 }
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in if enabled && !m.pressed { m.pressed = true; m.wake() } }
            .onEnded { _ in
                guard m.pressed else { return }
                m.pressed = false; isOn.toggle(); m.wake()
            })
        .onChange(of: isOn) { m.wake() }
    }

    private func trackView(palette: GlassPalette, u: Double, w: Double) -> some View {
        Capsule().fill(palette.track)
            .overlay(Capsule().fill(GlassPalette.accent).opacity(Glass.clamp(m.pos.x)))
            .frame(width: w, height: height)
    }

    private func knobGlass(palette: GlassPalette, u: Double, w: Double) -> some View {
        let pad = (track.height - knob.height) / 2
        let travel = track.width - knob.width - pad * 2
        let k = knob.height * 1.55 / 120
        let lens = pressedLens(m.press.x, rest: knob, lens: CGSize(width: knob.width * 1.55, height: knob.height * 1.55),
                               frostAtRest: 1, k: k, refraction: 26, unit: u, color: SIMD3(1, 1, 1))
        let padX = margin.x * u, padTop = margin.top * u, padBottom = margin.bottom * u
        let canvas = CGSize(width: w + 2 * padX, height: height + padTop + padBottom)
        let center = CGPoint(x: (margin.x + pad + knob.width / 2 + m.pos.x * travel) * u, y: (margin.top + track.height / 2) * u)
        var look = GlassLook(height: height, hx: lens.hx * u, hy: lens.hy * u)
        look.optics = lens.optics
        return GlassCanvas(look: look, size: CGSize(width: w, height: height), padX: padX, padTop: padTop, padBottom: padBottom,
                           center: center) {
            ZStack(alignment: .topLeading) {
                GlassStageBackdrop(origin: CGPoint(x: frame.minX - padX, y: frame.minY - padTop), size: canvas)
                trackView(palette: palette, u: u, w: w).drawingGroup().offset(x: padX, y: padTop)
            }
            .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
        }
        .offset(x: -padX, y: -padTop)
    }
}

struct GlassCheckbox: View {
    @Binding var isOn: Bool
    /// sm 18, md 22, lg 28.
    var box: CGFloat = 22
    var circle = false
    /// Zachter glas in rust: minder randlicht en schaduw (een klein vinkje op een kaart).
    var subtle = false

    @StateObject private var m: GlassPair

    init(isOn: Binding<Bool>, box: CGFloat = 22, circle: Bool = false, subtle: Bool = false) {
        _isOn = isOn
        self.box = box
        self.circle = circle
        self.subtle = subtle
        _m = StateObject(wrappedValue: GlassPair(on: isOn.wrappedValue))
    }
    @State private var frame: CGRect = .zero
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let palette = GlassPalette(dark: scheme == .dark)
        let u = box / 100
        TimelineView(.animation(minimumInterval: nil, paused: !m.running)) { timeline in
            let _ = m.advance(timeline.date) { fill, press, pressed, dt in
                let a = fill.step(to: isOn ? 1 : 0, (18, 1), dt)
                let b = press.step(to: pressed ? 1 : 0, Glass.press, dt)
                return a || b
            }
            boxView(palette: palette)
                .overlay(alignment: .topLeading) { cap(palette: palette, u: u) }
        }
        .frame(width: box, height: box)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(GlassSpace.stage)) }) { frame = $0 }
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in if enabled && !m.pressed { m.pressed = true; m.wake() } }
            .onEnded { _ in
                guard m.pressed else { return }
                m.pressed = false; isOn.toggle(); m.wake()
            })
        .accessibilityElement()
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? "aan" : "uit")
        .accessibilityAction { if enabled { isOn.toggle() } }
        .onChange(of: isOn) { m.wake() }
    }

    private var radius: Double { circle ? 50 : 30 }

    private func boxView(palette: GlassPalette) -> some View {
        let p = Glass.clamp(m.pos.x)
        let shape = RoundedRectangle(cornerRadius: radius / 100 * box)
        return ZStack {
            // Ingetogen (subtaken): het lege vak een tik lichter.
            shape.fill(palette.recess).opacity(subtle && scheme != .dark ? 0.55 : 1)
            // In donker viel het lege vak (wit op 6%) weg tegen het glas: een dunne lichte rand erbij.
            if scheme == .dark { shape.strokeBorder(.white.opacity(0.28 * (1 - p)), lineWidth: 1) }
            shape.fill(GlassPalette.accent).opacity(p)
            Path { path in
                path.move(to: CGPoint(x: box * 0.23, y: box * 0.52))
                path.addLine(to: CGPoint(x: box * 0.42, y: box * 0.70))
                path.addLine(to: CGPoint(x: box * 0.79, y: box * 0.30))
            }
            // Het vinkje tekent zich in terwijl de vulling komt.
            .trim(from: 0, to: p)
            .stroke(.white, style: StrokeStyle(lineWidth: box * 0.13, lineCap: .round, lineJoin: .round))
            .opacity(p)
        }
        .frame(width: box, height: box)
    }

    private func cap(palette: GlassPalette, u: Double) -> some View {
        let swell = 1.18, cap = 1.2
        let k = 100 * cap * swell / 120
        var lens = pressedLens(m.press.x, rest: CGSize(width: 100 * cap, height: 100 * cap),
                               lens: CGSize(width: 100 * cap * swell, height: 100 * cap * swell), frostAtRest: 0, k: k,
                               restRefraction: 37 * k * 0.55, unit: u, color: SIMD3(1, 1, 1))
        lens.optics.light = subtle ? (0.28, 0.03, 0.04, 0.12) : (0.55, 0.08, 0.1, 0.3)
        if subtle { lens.optics.shadow *= 0.35 }
        let padX = 40 * u, padTop = 40 * u, padBottom = 120 * u
        let canvas = CGSize(width: box + 2 * padX, height: box + padTop + padBottom)
        var look = GlassLook(height: box, hx: lens.hx * u, hy: lens.hy * u, radius: radius * (lens.hy / 50) * u)
        look.optics = lens.optics
        return GlassCanvas(look: look, size: CGSize(width: box, height: box), padX: padX, padTop: padTop, padBottom: padBottom) {
            ZStack(alignment: .topLeading) {
                GlassStageBackdrop(origin: CGPoint(x: frame.minX - padX, y: frame.minY - padTop), size: canvas)
                // Plat gemaakt: anders liet de laag onder het glas de vulling weg zodra het vinkje er stond.
                boxView(palette: palette).drawingGroup().offset(x: padX, y: padTop)
            }
            .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
        }
        .offset(x: -padX, y: -padTop)
    }
}

/// Een badge: getint glas in een eigen kleur, met witte tekst. Reageert niet op de aanwijzer.
struct GlassBadge: View {
    var text: String
    var color: SIMD3<Double> = GlassPalette.orangeRGB
    @State private var frame: CGRect = .zero

    var body: some View {
        let h = 24.0
        Text(text)
            .font(.geist(12, .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(height: h)
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(GlassSpace.stage)) }) { frame = $0 }
            .background(alignment: .topLeading) {
                let padX = 8.0, padTop = 10.0, padBottom = (h * 0.8 + 4).rounded()
                let size = frame.size == .zero ? CGSize(width: 60, height: h) : frame.size
                let look = GlassLook(material: .tinted(color), height: h, hx: size.width / 2, hy: h / 2)
                GlassCanvas(look: look, size: size, padX: padX, padTop: padTop, padBottom: padBottom) {
                    GlassStageBackdrop(origin: CGPoint(x: frame.minX - padX, y: frame.minY - padTop),
                                       size: CGSize(width: size.width + 2 * padX, height: h + padTop + padBottom))
                }
                .offset(x: -padX, y: -padTop)
            }
    }
}
