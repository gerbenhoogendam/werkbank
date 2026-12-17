import SwiftUI

// GlassButton van Liquid Glass UI (MIT): zwelt onder de aanwijzer, groeit bij indrukken, laat bij een druk licht
// binnen (GLOW en LIGHT) en laat zich een eindje meetrekken (PULL). Motion naar glass-layer.tsx en engine.ts.

/// De beweging van één knop: veren, licht en trekken, per frame gestapt.
final class GlassMotion: ObservableObject {
    @Published var running = false

    var press = GlassSpring(), growX = GlassSpring(), growY = GlassSpring(), scale = GlassSpring(1)
    var hovered = false
    var pressed = false
    // GLOW
    var glow = GlassSpring(), spread = GlassSpring()
    var glowAt = CGPoint.zero, hold = 0.0, level = 0.0, glowTune = Glass.glow
    // LIGHT
    var light = GlassSpring()
    var lightAt = CGPoint.zero
    // PULL
    var pullX = GlassSpring(), pullY = GlassSpring()
    var pullStart: CGPoint?
    var pullNow = CGPoint.zero
    // Druppel (Action Button)
    var drop = GlassSpring()
    var dropApart = false

    private var last: Date?
    private var asleep = false

    func wake() {
        if !running { running = true }
        asleep = false
    }

    /// Stapt alles naar `date`; zet `running` uit zodra alles stilstaat.
    func advance(_ date: Date, size: CGSize) {
        let dt = last.map { min(date.timeIntervalSince($0), 1.0 / 30) } ?? 1.0 / 60
        last = date
        guard dt > 0 else { return }
        let w = Double(size.width), h = Double(size.height)
        let hov = hovered ? 1.0 : 0.0
        let target = pressed ? Glass.pressScale : hovered ? Glass.hoverScale : 1
        var moving = false
        moving = press.step(to: pressed ? 1 : 0, Glass.press, dt) || moving
        moving = growX.step(to: hov, Glass.hoverX, dt) || moving
        moving = growY.step(to: hov, Glass.hoverY, dt) || moving
        moving = scale.step(to: target, Glass.press, dt) || moving
        moving = drop.step(to: dropApart && !pressed ? 1 : 0, dropApart && !pressed ? Glass.dropletOut : Glass.dropletIn, dt) || moving

        // GLOW: het licht komt op, houdt `hold` vast en vervaagt terwijl het zich verspreidt.
        let lit = pressed || hold > 0
        let holding = hold > 0
        hold = max(0, hold - dt)
        let g = glowTune
        let a = glow.step(to: lit ? level : 0, (lit ? g.rise : g.fade, 1), dt)
        let b = spread.step(to: lit || glow.x > 0.004 ? 1 : 0, (g.spreadSpeed, 1), dt)
        moving = holding || a || (b && glow.x > 0.004) || moving

        // LIGHT
        moving = light.step(to: pressed ? 1 : 0, pressed ? Glass.lightRise : Glass.lightFade, dt) || moving

        // PULL: klein glas volgt vanaf waar het werd ingedrukt, groter glas pas voorbij zijn rand.
        let longer = max(w, h)
        let small = longer <= Glass.pullSmallUntil
        var tx = 0.0, ty = 0.0
        if let start = pullStart {
            let dx = small ? pullNow.x - start.x : pullNow.x - min(max(pullNow.x, -w / 2), w / 2)
            let dy = small ? pullNow.y - start.y : pullNow.y - min(max(pullNow.y, -h / 2), h / 2)
            let limit = small ? Glass.pullSmallReach + Glass.pullSmallPerPx * longer
                              : min(Glass.pullMax, Glass.pullReach + Glass.pullPerPx * longer)
            tx = Glass.rubberBand(dx, limit: limit)
            ty = Glass.rubberBand(dy, limit: limit)
        }
        let spring = pullStart != nil
            ? (2 * Double.pi / (Glass.pullFollow + Glass.pullFollowPerPx * longer), 1.0)
            : (2 * Double.pi / Glass.pullRelease, 1 - Glass.pullReleaseBounce)
        moving = pullX.step(to: tx, spring, dt) || moving
        moving = pullY.step(to: ty, spring, dt) || moving
        moving = moving || pullStart != nil || pressed

        if !moving && !asleep {
            asleep = true
            DispatchQueue.main.async { [weak self] in
                guard let self, self.asleep else { return }
                self.running = false
            }
        }
    }

    /// De rek van een trek: langs de trek langer, dwars dunner (met de wortel).
    func stretch(_ size: CGSize) -> (x: Double, y: Double) {
        let w = max(Double(size.width), 1), h = max(Double(size.height), 1)
        let most = max(w, h) <= Glass.pullSmallUntil ? Glass.pullSmallStretchMax : Glass.pullStretchMax
        let along = { (s: GlassSpring, length: Double) in
            min(most, Glass.pullStretch * abs(s.x) / length + Glass.pullStretchPerSpeed * abs(s.v))
        }
        let kx = along(pullX, w), ky = along(pullY, h)
        return ((1 + kx) / (1 + ky).squareRoot(), (1 + ky) / (1 + kx).squareRoot())
    }

    /// Een druk op `point` (vanaf het midden): GLOW en LIGHT beginnen daar.
    func begin(at point: CGPoint, size: CGSize) {
        let w = Double(size.width), h = max(Double(size.height), 1)
        let small = 1 - Glass.smooth(2, 2.4, w / h)
        glowTune = Glass.GlowTune(
            amount: 3.55, stack: 3,
            reach: Glass.lerp(Glass.glow.reach, Glass.glowSmall.reach, small),
            spread: Glass.lerp(Glass.glow.spread, Glass.glowSmall.spread, small),
            hold: 0.2,
            rise: Glass.lerp(Glass.glow.rise, Glass.glowSmall.rise, small),
            fade: 5.5, spreadSpeed: 5)
        if glow.x < 0.08 { spread = GlassSpring() }
        glowAt = CGPoint(x: min(max(point.x, -w / 2), w / 2), y: min(max(point.y, -h / 2), h / 2))
        level = min(max(glow.x, 0) + 1, glowTune.stack)
        hold = glowTune.hold
        lightAt = point
        pressed = true
        pullStart = point
        pullNow = point
        wake()
    }

    func end() {
        pressed = false
        pullStart = nil
        wake()
    }

    /// Een lichte flits in het midden, zonder druk (een glas dat vanzelf landt).
    func flash(brief: Bool) {
        if glow.x < 0.08 { spread = GlassSpring() }
        glowTune = brief ? Glass.glowBrief : Glass.glow
        glowAt = .zero
        level = min(max(glow.x, 0) + 1, glowTune.stack)
        hold = glowTune.hold
        wake()
    }

    func look(material: GlassLook.Material, size: CGSize, pageLight: Bool, aim: (Double, Double)) -> GlassLook {
        let w = Double(size.width), h = Double(size.height)
        let p = Glass.clamp(press.x, -0.12, 1.15)
        let k = Glass.lerp(1, Glass.pressScale, p)
        let grow = h * Glass.hoverGrow
        let s = stretch(size)
        var l = GlassLook(material: material, height: h,
                          hx: ((w / 2) * k + grow * growX.x) * s.x,
                          hy: ((h / 2) * k + grow * growY.x) * s.y)
        l.press = press.x
        l.aim = aim
        if glow.x > 0.004 {
            let g = glowTune
            let kk = max(0.5, scale.x)
            l.glow = (glowAt.x / kk, glowAt.y / kk, h * (g.reach + g.spread * Glass.clamp(spread.x)), max(0, glow.x) * g.amount)
        }
        if light.x > 0 {
            let span = min(max(Glass.lightSize * 2 * max(l.hx, l.hy), Glass.lightMin), Glass.lightMax)
            l.shine = (lightAt.x, lightAt.y, span, Glass.clamp(light.x) * (pageLight ? Glass.lightStrength : Glass.lightStrengthDark))
        }
        return l
    }
}

enum GlassButtonSize {
    /// `xs`: zo hoog als de ronde knopjes op een kaart (de plus in een kolomkop).
    case xs, sm, md, lg, xl

    var height: CGFloat { switch self { case .xs: 26; case .sm: 32; case .md: 40; case .lg: 48; case .xl: 64 } }
    var padding: CGFloat { switch self { case .xs: 12; case .sm: 16; case .md: 20; case .lg: 24; case .xl: 32 } }
    var font: CGFloat { switch self { case .xs: 12; case .sm: 13; case .md: 14; case .lg: 15; case .xl: 18 } }
    var gap: CGFloat { switch self { case .xs: 4; case .sm: 6; case .md: 8; case .lg: 8; case .xl: 10 } }
    var icon: CGFloat { switch self { case .xs: 12; case .sm: 14; case .md: 16; case .lg: 18; case .xl: 20 } }
}

/// Een glazen knop. Helder glas buigt het vlak eronder; getint glas heeft een eigen kleur (`tint`).
struct GlassButton<Label: View>: View {
    var material: GlassLook.Material = .clear(tint: 0.6)
    var size: GlassButtonSize = .md
    /// Breedte vast (een rond icoon); anders zo breed als het label met de opvulling.
    var width: CGFloat? = nil
    var foreground: Color? = nil
    var action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        GlassHost(material: material, height: size.height, width: width, action: action) { _ in
            label
                .font(.geist(size.font, .semibold))
                .padding(.horizontal, width == nil ? size.padding : 0)
                .foregroundStyle(foreground ?? defaultText)
        }
    }

    @Environment(\.colorScheme) private var scheme
    private var defaultText: Color {
        switch material {
        case .clear: scheme == .dark ? .white : Color(glassHex: 0x171717)
        case .tinted: .white
        }
    }
}

extension GlassButton where Label == GlassButtonLabel {
    init(_ title: String = "", icon: GlassIcon? = nil, iconFirst: Bool = false, material: GlassLook.Material = .clear(tint: 0.6),
         size: GlassButtonSize = .md, width: CGFloat? = nil, foreground: Color? = nil, action: @escaping () -> Void) {
        self.material = material
        self.size = size
        self.width = width
        self.foreground = foreground
        self.action = action
        self.label = GlassButtonLabel(title: title, icon: icon, iconFirst: iconFirst, size: size)
    }
}

struct GlassButtonLabel: View {
    var title: String
    var icon: GlassIcon?
    var iconFirst: Bool
    var size: GlassButtonSize

    var body: some View {
        HStack(spacing: size.gap) {
            if iconFirst, let icon { GlassIconView(icon: icon, size: size.icon) }
            if !title.isEmpty { Text(title).lineLimit(1).fixedSize() }
            if !iconFirst, let icon { GlassIconView(icon: icon, size: size.icon) }
        }
    }
}

/// De gastheer van glas met knopgedrag: meet zich op het vlak, tekent het glas eronder en beweegt de inhoud mee.
/// `content` krijgt de beweging, voor wie er iets mee wil (de druppel van Action Button).
struct GlassHost<Content: View>: View {
    var material: GlassLook.Material
    var height: CGFloat
    var width: CGFloat? = nil
    var droplet: ((GlassMotion, CGSize) -> (x: Double, r: Double, k: Double, bodyX: Double)?)? = nil
    var action: () -> Void
    @ViewBuilder var content: (GlassMotion) -> Content

    @StateObject private var motion = GlassMotion()
    @State private var frame: CGRect = .zero
    @EnvironmentObject private var pointer: GlassPointer
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.glassStage) private var stage

    /// Glas is nooit smaller dan rond: een vaste breedte minstens de hoogte, een vrije breedte ook (eis van de eigenaar).
    private var roundWidth: CGFloat? { width.map { max($0, height) } }

    var body: some View {
        let size = frame.size == .zero ? CGSize(width: roundWidth ?? height, height: height) : frame.size
        TimelineView(.animation(minimumInterval: nil, paused: !motion.running)) { timeline in
            let _ = motion.advance(timeline.date, size: size)
            let s = motion.stretch(size)
            content(motion)
                .frame(minWidth: width == nil ? height : nil)
                .frame(width: roundWidth, height: height)
                .scaleEffect(x: motion.scale.x * s.x, y: motion.scale.x * s.y)
                .offset(x: motion.pullX.x, y: motion.pullY.x)
                .background(alignment: .topLeading) { glass(size: size) }
        }
        .frame(width: roundWidth, height: height)
        .contentShape(Capsule())
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(GlassSpace.stage)) }) { frame = $0 }
        .onHover { inside in
            motion.hovered = inside && enabled
            motion.wake()
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard enabled else { return }
                    let p = CGPoint(x: value.location.x - size.width / 2, y: value.location.y - size.height / 2)
                    if !motion.pressed { motion.begin(at: p, size: size) }
                    motion.pullNow = p
                    motion.wake()
                }
                .onEnded { value in
                    guard motion.pressed else { return }
                    motion.end()
                    let inside = CGRect(origin: .zero, size: size).insetBy(dx: -8, dy: -8).contains(value.location)
                    if inside { action() }
                }
        )
        // Voor VoiceOver en toegankelijkheid een gewone knop (de sleepbeweging alleen is geen knop).
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if enabled { action() } }
        .opacity(enabled ? 1 : 0.4)
    }

    @ViewBuilder
    private func glass(size: CGSize) -> some View {
        let w = Double(size.width), h = Double(size.height)
        let p = Glass.clamp(motion.press.x, -0.12, 1.15)
        let k = Glass.lerp(1, Glass.pressScale, p)
        let grow = h * Glass.hoverGrow
        let pulled = motion.pullStart != nil || abs(motion.pullX.x) > 0.01 || abs(motion.pullY.x) > 0.01
        let most = pulled ? (max(w, h) <= Glass.pullSmallUntil ? Glass.pullSmallStretchMax : Glass.pullStretchMax) : 0
        let reach = (w / 2) * k + grow * motion.growX.x
        let hy = (h / 2) * k + grow * motion.growY.x
        let drop = droplet?(motion, size)
        let dropReach = drop.map { $0.x + hy } ?? 0
        let padX = max(8, ceil(max(reach, dropReach) * (1 + most) - w / 2 + 2), 5)
        let padTop = max(10, ceil(hy * (1 + most) - h / 2 + 2), 5)
        let padBottom = (h * 0.8 + 4).rounded()
        let pageL = stage.surfaceRGB(GlassPalette(dark: scheme == .dark))
        let light = 0.2126 * pageL.x + 0.7152 * pageL.y + 0.0722 * pageL.z
        let look = withDroplet(motion.look(material: material, size: size, pageLight: Glass.smooth(0.25, 0.6, light) > 0.5,
                                           aim: aim(size: size)), drop)
        let origin = CGPoint(x: frame.minX + motion.pullX.x - padX, y: frame.minY + motion.pullY.x - padTop)
        let canvas = CGSize(width: w + 2 * padX, height: h + padTop + padBottom)
        GlassCanvas(look: look, size: size, padX: padX, padTop: padTop, padBottom: padBottom) {
            GlassStageBackdrop(origin: origin, size: canvas)
        }
        .offset(x: -padX, y: -padTop)
    }

    private func withDroplet(_ look: GlassLook, _ drop: (x: Double, r: Double, k: Double, bodyX: Double)?) -> GlassLook {
        guard let drop else { return look }
        var l = look
        l.droplet = (drop.x, drop.r, drop.k)
        l.bodyX = drop.bodyX
        return l
    }

    /// De richting van de cursor vanaf het midden van het glas, in halve graden; recht omhoog zonder cursor.
    private func aim(size: CGSize) -> (Double, Double) {
        guard let at = pointer.location else { return (-Double.pi / 2, 0) }
        let dx = at.x - frame.midX, dy = at.y - frame.midY
        guard hypot(dx, dy) > 0.5 else { return (-Double.pi / 2, 0) }
        return ((atan2(dy, dx) * 360 / Double.pi).rounded() * Double.pi / 360, 1)
    }
}
