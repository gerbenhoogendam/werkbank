import CoreText
import SwiftUI

// Vloeibaar glas naar Liquid Glass UI (MIT, © 2026 Bilal Abdullah Gürşen, github.com/bilalgursen/liquid-glass).
// De getallen hieronder komen uit engine.ts en glass-layer.tsx van die bibliotheek; verander ze niet op gevoel.

// MARK: Veren en constanten

/// Gedempte veer, dezelfde stap als `stepSpring` in engine.ts. `omega` = snelheid (rad/s), `zeta` = demping.
struct GlassSpring {
    var x: Double = 0
    var v: Double = 0

    init(_ x: Double = 0) { self.x = x }

    /// Waar zolang hij nog beweegt.
    @discardableResult
    mutating func step(to target: Double, _ s: (omega: Double, zeta: Double), _ dt: Double) -> Bool {
        let d = x - target
        let omega = s.omega, zeta = s.zeta
        if zeta > 0.9995 {
            let b = v + omega * d
            let e = exp(-omega * dt)
            x = target + (d + b * dt) * e
            v = (v - omega * b * dt) * e
        } else {
            let wd = omega * (1 - zeta * zeta).squareRoot()
            let b = (v + zeta * omega * d) / wd
            let e = exp(-zeta * omega * dt)
            let c = cos(wd * dt), s = sin(wd * dt)
            let nx = (d * c + b * s) * e
            x = target + nx
            v = e * wd * (b * c - d * s) - zeta * omega * nx
        }
        let scale = max(1, abs(target))
        if abs(x - target) < 5e-4 * scale && abs(v) < 0.005 * scale {
            x = target
            v = 0
            return false
        }
        return true
    }
}

enum Glass {
    static let designHeight = 120.0
    static let pressScale = 1.08
    static let hoverScale = 1.04
    static let hoverGrow = 0.08

    static let press = (omega: 16.0, zeta: 0.6)
    static let hoverX = (omega: 17.0, zeta: 0.42)
    static let hoverY = (omega: 12.0, zeta: 0.34)
    static let dropletOut = (omega: 5.0, zeta: 0.72)
    static let dropletIn = (omega: 13.0, zeta: 0.7)
    static let slide = (omega: 14.0, zeta: 0.75)
    static let drag = (omega: 40.0, zeta: 0.999)

    /// GLOW: licht dat een druk binnenlaat (brede knoppen), en GLOW_SMALL voor kleine.
    struct GlowTune { var amount = 3.55, stack = 3.0, reach = 1.65, spread = 3.0, hold = 0.2, rise = 60.0, fade = 5.5, spreadSpeed = 5.0 }
    static let glow = GlowTune()
    static let glowSmall = GlowTune(reach: 0.7, spread: 0.7, rise: 24)
    static let glowBrief = GlowTune(hold: 0.05, rise: 90, fade: 11, spreadSpeed: 10)

    /// LIGHT: wit onder een druk.
    static let lightStrength = 0.3, lightStrengthDark = 0.16, lightSize = 0.9, lightMin = 36.0, lightMax = 180.0
    static let lightRise = (omega: 2 * Double.pi / 0.24, zeta: 0.8)
    static let lightFade = (omega: 2 * Double.pi / 0.42, zeta: 1.0)

    /// PULL: glas dat een vastgehouden aanwijzer achter zich aan trekt.
    static let pullSmallUntil = 72.0, pullSmallReach = 4.0, pullSmallPerPx = 0.15, pullReach = 3.0, pullPerPx = 0.04, pullMax = 10.0
    static let pullResistance = 0.55, pullFollow = 0.18, pullFollowPerPx = 5e-4, pullRelease = 0.5, pullReleaseBounce = 0.42
    static let pullStretch = 0.5, pullStretchPerSpeed = 7e-5, pullSmallStretchMax = 0.2, pullStretchMax = 0.12

    static func rubberBand(_ offset: Double, limit: Double, resistance: Double = pullResistance) -> Double {
        guard limit > 0 else { return 0 }
        return (offset < 0 ? -1 : 1) * limit * (1 - 1 / ((abs(offset) * resistance) / limit + 1))
    }

    static func smooth(_ a: Double, _ b: Double, _ v: Double) -> Double {
        let t = min(max((v - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    static func clamp(_ v: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double { min(max(v, lo), hi) }
}

// MARK: Kleuren en letters van de site

/// De kleuren van liquidglass.onemorethink.dev (styles.css en tokens.ts).
struct GlassPalette {
    let dark: Bool
    /// `--stage`: het vlak waarop het glas ligt.
    var stage: Color { dark ? Color(glassHex: 0x121315) : Color(glassHex: 0xECECEE) }
    var stageRGB: SIMD3<Double> { dark ? Self.rgb(0x121315) : Self.rgb(0xECECEE) }
    /// `--background`.
    var background: Color { dark ? Color(glassHex: 0x08090A) : Color(glassHex: 0xFBFBFC) }
    var text: Color { dark ? .white : Color(glassHex: 0x171717) }
    /// neutral-500 / neutral-400.
    var muted: Color { dark ? Color(glassHex: 0xA1A1A1) : Color(glassHex: 0x737373) }
    var gridLine: Color { dark ? .white.opacity(0.1) : .black.opacity(0.1) }
    var border: Color { dark ? .white.opacity(0.1) : .black.opacity(0.08) }
    /// bg-black/[0.05], dark:bg-white/[0.08]: de goot van tabs en velden.
    var well: Color { dark ? .white.opacity(0.08) : .black.opacity(0.05) }
    /// De blauwe knoppen (#0a6cff, getint glas).
    static let blue = Color(glassHex: 0x0A6CFF)
    static let blueRGB = rgb(0x0A6CFF)
    /// Het oranje van de Snooze-knop: orange-500, oklch(0.705 0.213 47.6).
    static let orange = Color(glassHex: 0xFF6900)
    static let orangeRGB = rgb(0xFF6900)

    static func rgb(_ hex: UInt32) -> SIMD3<Double> {
        SIMD3(Double((hex >> 16) & 255) / 255, Double((hex >> 8) & 255) / 255, Double(hex & 255) / 255)
    }
}

extension Color {
    init(glassHex hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255, opacity: 1)
    }
}

extension Font {
    /// Geist, de letter van de site (OFL; zit in de app).
    static func geist(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        GlassFonts.register()
        let name = switch weight {
        case .semibold, .bold, .heavy, .black: "Geist-SemiBold"
        case .medium: "Geist-Medium"
        default: "Geist-Regular"
        }
        return .custom(name, fixedSize: size)
    }

    static func geistMono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        GlassFonts.register()
        return .custom(weight == .medium ? "GeistMono-Medium" : "GeistMono-Regular", fixedSize: size)
    }

    /// Cal Sans, de koppen van de site (alleen gewicht 400).
    static func calSans(_ size: CGFloat) -> Font {
        GlassFonts.register()
        return .custom("CalSans-Regular", fixedSize: size)
    }
}

enum GlassFonts {
    private static let once: Void = {
        for name in ["Geist-Regular", "Geist-Medium", "Geist-SemiBold", "GeistMono-Regular", "GeistMono-Medium", "CalSans-Regular"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }()

    static func register() { _ = once }
}

// MARK: Het vlak (stage) met raster

/// Het vlak waarop glas ligt. Glas tekent wat eronder ligt zelf na (kleur en raster) en buigt dat; daarvoor moet
/// het weten waar het op het vlak staat.
struct GlassStageInfo: Equatable {
    var size: CGSize = .zero
    var grid = true
    var cols = 13
    var rows = 7
    var dark = false
    /// Kleur van het vlak als het niet het podium van de site is (een kaart, een paneel in een thema).
    var surface: SIMD3<Double>? = nil

    func surfaceRGB(_ palette: GlassPalette) -> SIMD3<Double> { surface ?? palette.stageRGB }
    func surfaceColor(_ palette: GlassPalette) -> Color {
        surface.map { Color(.sRGB, red: $0.x, green: $0.y, blue: $0.z) } ?? palette.stage
    }
}

private struct GlassStageKey: EnvironmentKey {
    static let defaultValue = GlassStageInfo()
}

extension EnvironmentValues {
    var glassStage: GlassStageInfo {
        get { self[GlassStageKey.self] }
        set { self[GlassStageKey.self] = newValue }
    }
}

enum GlassSpace {
    static let stage = "glassStage"
}

/// Een vlak (`bg-stage`) met optioneel het raster van de site: cellen van 40 pt, elk met een lijn boven en links,
/// vervagend naar buiten, in het midden van het vlak.
struct GlassStage<Content: View>: View {
    var grid = true
    var cols = 13
    var rows = 7
    /// Eigen kleur van het vlak; met `paints == false` tekent de stage niets en ligt het glas op wat er al staat.
    var surface: SIMD3<Double>? = nil
    var paints = true
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme
    @State private var size: CGSize = .zero
    @StateObject private var pointer = GlassPointer()

    var body: some View {
        let palette = GlassPalette(dark: scheme == .dark)
        let info = GlassStageInfo(size: size, grid: grid, cols: cols, rows: rows, dark: scheme == .dark, surface: surface)
        content
            .environmentObject(pointer)
            .frame(maxWidth: paints ? .infinity : nil, maxHeight: paints ? .infinity : nil)
            .background {
                if paints {
                    ZStack {
                        info.surfaceColor(palette)
                        if grid { GlassGrid(cols: cols, rows: rows, color: palette.gridLine) }
                    }
                }
            }
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { size = $0 }
            .onContinuousHover(coordinateSpace: .named(GlassSpace.stage)) { phase in
                switch phase {
                case .active(let at): pointer.location = at
                case .ended: pointer.location = nil
                }
            }
            .coordinateSpace(name: GlassSpace.stage)
            .environment(\.glassStage, info)
    }
}

extension View {
    /// Glas op een bestaand vlak (een kaart, een paneel): de kleur die eronder ligt, zonder podium of raster.
    func glassSurface(_ rgb: SIMD3<Double>) -> some View {
        GlassStage(grid: false, surface: rgb, paints: false) { self }
    }
}

struct GlassGrid: View {
    var cols = 13
    var rows = 7
    var color: Color

    var body: some View {
        Canvas { ctx, size in
            let cell = 40.0
            let ox = (size.width - Double(cols) * cell) / 2
            let oy = (size.height - Double(rows) * cell) / 2
            for r in 0..<rows {
                for c in 0..<cols {
                    let d = hypot((Double(c) - Double(cols - 1) / 2) / (Double(cols) / 2),
                                  (Double(r) - Double(rows - 1) / 2) / (Double(rows) / 2))
                    let fade = min(1, max(0, (1 - d) / 0.45))
                    guard fade > 0 else { continue }
                    let x = ox + Double(c) * cell, y = oy + Double(r) * cell
                    var lines = Path()
                    lines.addRect(CGRect(x: x, y: y, width: cell, height: 1))
                    lines.addRect(CGRect(x: x, y: y, width: 1, height: cell))
                    ctx.fill(lines, with: .color(color.opacity(fade)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Eén raster over een heel vlak (het bord), getekend door elk deel ervan (een kolom) voor zijn eigen stuk: de lijnen
/// lopen door van kolom tot kolom en vervagen vanuit het midden van het hele vlak.
/// Afstand, dikte en kleur komen uit Voorkeuren › Weergave (alleen Glas).
struct GlassSpanGrid: View {
    /// Het hele vlak en waar dit deel erin ligt.
    var whole: CGSize
    var frame: CGRect
    var color: Color
    @AppStorage(SettingsKey.glasGridCell) private var cellSetting = 40.0
    @AppStorage(SettingsKey.glasGridWidth) private var lineWidth = 1.0
    @AppStorage(SettingsKey.glasGridColor) private var colorHex = -1
    @AppStorage(SettingsKey.glasGridDots) private var dots = false

    /// Het hele vlak in één keer.
    init(size: CGSize, color: Color) {
        self.init(whole: size, frame: CGRect(origin: .zero, size: size), color: color)
    }

    init(whole: CGSize, frame: CGRect, color: Color) {
        self.whole = whole
        self.frame = frame
        self.color = color
    }

    var body: some View {
        // Een eigen kleur krijgt dezelfde dekking als de standaardlijn (10 %), anders overstemt hij alles.
        let color = colorHex < 0 ? color : Color(hex: UInt32(colorHex), opacity: 0.35)
        Canvas { ctx, _ in
            let cell = max(6, cellSetting)
            guard whole.width > 0, whole.height > 0 else { return }
            let cols = max(3, Int(whole.width / cell)), rows = max(3, Int(whole.height / cell))
            let ox = (whole.width - Double(cols) * cell) / 2
            let oy = (whole.height - Double(rows) * cell) / 2
            let c0 = max(0, Int(((frame.minX - ox) / cell).rounded(.down)))
            let c1 = min(cols - 1, Int(((frame.maxX - ox) / cell).rounded(.up)))
            let r0 = max(0, Int(((frame.minY - oy) / cell).rounded(.down)))
            let r1 = min(rows - 1, Int(((frame.maxY - oy) / cell).rounded(.up)))
            guard c0 <= c1, r0 <= r1 else { return }
            // Per vervaagtrede één pad: ook een fijn raster (veel cellen) blijft zo een handvol tekenopdrachten.
            let steps = 20
            var paths = [Path](repeating: Path(), count: steps + 1)
            // Een stip: twee keer de lijndikte breed, op het kruispunt.
            let dot = max(1, lineWidth * 2)
            for r in r0...r1 {
                for c in c0...c1 {
                    let d = hypot((Double(c) - Double(cols - 1) / 2) / (Double(cols) / 2),
                                  (Double(r) - Double(rows - 1) / 2) / (Double(rows) / 2))
                    let fade = min(1, max(0, (1 - d) / 0.45))
                    let step = Int((fade * Double(steps)).rounded())
                    guard step > 0 else { continue }
                    let x = ox + Double(c) * cell - frame.minX, y = oy + Double(r) * cell - frame.minY
                    if dots {
                        paths[step].addEllipse(in: CGRect(x: x - dot / 2, y: y - dot / 2, width: dot, height: dot))
                    } else {
                        paths[step].addRect(CGRect(x: x, y: y, width: cell, height: lineWidth))
                        paths[step].addRect(CGRect(x: x, y: y, width: lineWidth, height: cell))
                    }
                }
            }
            // Stippen zijn klein: dekkender dan lijnen, anders zie je ze niet.
            let strength = dots ? 2.5 : 1
            for step in 1...steps where !paths[step].isEmpty {
                ctx.fill(paths[step], with: .color(color.opacity(min(1, Double(step) / Double(steps) * strength))))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: De aanwijzer (het licht van de cursor)

/// Waar de cursor is, voor het randlicht dat ernaar leunt. Gedeeld door al het glas in een venster.
final class GlassPointer: ObservableObject {
    @Published var location: CGPoint?
    var mix = 0.0
}

// MARK: Glas tekenen

/// Wat de shader van één glas nodig heeft, in punten tenzij anders vermeld.
struct GlassLook {
    enum Material: Equatable { case clear(tint: Double), tinted(SIMD3<Double>) }

    var material: Material = .clear(tint: 0.6)
    /// Hoogte waarop het glas is ontworpen (de ontwerpeenheid = deze / 120).
    var height: Double
    var hx: Double
    var hy: Double
    var radius: Double = 999
    var press: Double = 0
    /// Druppel (Action Button): x vanaf het midden, straal, zachtheid; en de verschuiving van het lijf.
    var droplet: (x: Double, r: Double, k: Double)? = nil
    var bodyX: Double = 0
    /// Gloed en licht, punten vanaf het midden van het glas.
    var glow: (x: Double, y: Double, r: Double, amount: Double)? = nil
    var shine: (x: Double, y: Double, r: Double, white: Double)? = nil
    var aim: (angle: Double, mix: Double) = (-Double.pi / 2, 0)
    /// Eigen optiek (Tabs-lens, schakelaar): vervangt de berekening van een knop.
    var optics: Optics? = nil

    struct Optics {
        var unit: Double
        var bevel: Double
        var band: Double = 0
        var refract: Double
        var magnify: Double = 0
        var dispersion: Double = 0.12
        var blurCenter: Double = 0.35
        var blurEdge: Double = 2.2
        var frost: Double
        var shadow: Double
        var shadowSoft: Double
        var shadowOffset: Double
        var strength: Double = 1
        var color: SIMD3<Double>? = nil
        var edgeClear: Double = 0
        /// Randlicht, caustic, binnenschaduw, top-reflectie, als ze niet allemaal met `strength` meegaan.
        var light: (rim: Double, caustic: Double, inner: Double, topRefl: Double)? = nil
    }
}

/// Eén glas, getekend met de shader over een kopie van wat eronder ligt (`backdrop`). Het canvas is groter dan het
/// glas: ruimte voor de slagschaduw (onder) en het zwellen (opzij en boven), zoals in glass-layer.tsx.
struct GlassCanvas<Backdrop: View>: View {
    var look: GlassLook
    var size: CGSize
    var padX: Double
    var padTop: Double
    var padBottom: Double
    /// Midden van het glas in het canvas; anders het midden van `size`.
    var center: CGPoint? = nil
    @ViewBuilder var backdrop: Backdrop
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.glassStage) private var stage

    var body: some View {
        let palette = GlassPalette(dark: scheme == .dark)
        let w = size.width + 2 * padX, h = size.height + padTop + padBottom
        backdrop
            .frame(width: w, height: h)
            .layerEffect(shader(palette: palette, w: w, h: h), maxSampleOffset: CGSize(width: 24, height: 24))
            .frame(width: w, height: h)
            .allowsHitTesting(false)
    }

    private func shader(palette: GlassPalette, w: Double, h: Double) -> Shader {
        let l = look
        let surface = stage.surfaceRGB(palette)
        let dpr = Double(displayScale)
        var o: GlassLook.Optics
        var textured = 1.0
        var color = SIMD3<Double>(1, 1, 1)
        if let given = l.optics {
            o = given
            color = given.color ?? color
        } else {
            let pc = Glass.clamp(l.press)
            let unit = l.height / Glass.designHeight
            o = .init(unit: unit, bevel: Glass.lerp(Glass.designHeight * 0.42, 62, pc), refract: 0, frost: 0,
                      shadow: 0.12 * Glass.lerp(0.55, 1, pc), shadowSoft: 34 * Glass.lerp(0.6, 1, pc),
                      shadowOffset: 22 * Glass.lerp(0.5, 1, pc))
            switch l.material {
            case .clear(let tint):
                let luminance = 0.2126 * surface.x + 0.7152 * surface.y + 0.0722 * surface.z
                color = luminance > 0.5 ? SIMD3(1, 1, 1) : SIMD3(0, 0, 0)
                o.refract = Glass.lerp(44, 37, pc)
                o.frost = Glass.clamp(tint)
            case .tinted(let rgb):
                textured = 0
                color = rgb
                o.edgeClear = 0.2
            }
        }
        let u = o.unit
        let s = o.strength
        let blurShift = log2(max(u * dpr / 2.27, 1e-3))
        let cx = center?.x ?? padX + size.width / 2, cy = center?.y ?? padTop + size.height / 2
        let glow = l.glow ?? (0, 0, 1, 0)
        let shine = l.shine ?? (0, 0, 1, 0)
        let drop = l.droplet ?? (0, 0, 0)
        let f = { (v: Double) in Float(v) }
        return ShaderLibrary.liquidGlass(
            .float4(f(cx), f(cy), f(l.hx), f(l.hy)),
            .float4(f(u), f(dpr), f(l.radius / u), f(max(o.bevel, 2))),
            .float4(f(drop.x / u), f(drop.r / u), f(drop.k / u), f(l.bodyX / u)),
            .float4(f(o.refract), f(o.magnify), f(o.dispersion), f(o.frost)),
            .float4(f(o.blurCenter), f(o.blurEdge), f(blurShift), f(textured)),
            .float4(f(o.light?.rim ?? 0.55 * s), f(o.light?.caustic ?? 0.08 * s), f(o.light?.inner ?? 0.1 * s),
                    f(o.light?.topRefl ?? 0.3 * s)),
            .float4(f(o.light == nil ? o.shadow * s : o.shadow), f(o.shadowSoft), f(o.shadowOffset),
                    f(o.light.map { 0.02 * $0.topRefl / 0.3 } ?? 0.02 * s)),
            .float4(f(surface.x), f(surface.y), f(surface.z), f(o.edgeClear)),
            .float4(f(color.x), f(color.y), f(color.z), f(o.band)),
            .float4(f(glow.x / u), f(glow.y / u), f(glow.r / u), f(glow.amount)),
            .float4(f(shine.x / u), f(shine.y / u), f(shine.r / u), f(shine.white)),
            .float4(f(cos(l.aim.angle)), f(sin(l.aim.angle)), f(l.aim.mix), f(textured)),
            .float4(1.6, 0.35, 0.02, 1),
            .float4(f(w), f(h), 0, 0)
        )
    }
}

/// Wat er onder een glas ligt: de kleur van het vlak en het raster, op de plek waar het glas op het vlak staat.
/// `origin`: waar de linkerbovenhoek van het canvas op het vlak ligt.
struct GlassStageBackdrop: View {
    var origin: CGPoint
    var size: CGSize
    @Environment(\.glassStage) private var stage
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = GlassPalette(dark: scheme == .dark)
        ZStack(alignment: .topLeading) {
            stage.surfaceColor(palette)
            if stage.grid && stage.size != .zero {
                GlassGrid(cols: stage.cols, rows: stage.rows, color: palette.gridLine)
                    .frame(width: stage.size.width, height: stage.size.height)
                    .offset(x: -origin.x, y: -origin.y)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }
}

/// Tekst die in rust rechts vervaagt en bij `running` doorloopt: "titel ▪ titel ▪ …", 40 pt per seconde.
struct Marquee: View {
    var text: String
    var running: Bool
    var font: Font = .werk(size: 12, weight: .semibold)
    /// Alleen doorlopen (en rechts vervagen) als de tekst niet past.
    var onlyIfLong = false
    @State private var unit: CGFloat = 0
    @State private var textW: CGFloat = 0
    @State private var boxW: CGFloat = 0
    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let long = !onlyIfLong || textW > boxW + 0.5
        let run = running && long
        TimelineView(.animation(paused: !run || still)) { tl in
            let t = run && !still && unit > 0 ? tl.date.timeIntervalSince(start) * 40 : 0
            HStack(spacing: 0) {
                ForEach(0..<(run ? 4 : 1), id: \.self) { k in
                    HStack(spacing: 0) {
                        Text(text).font(font).tracking(-0.12).lineLimit(1).fixedSize()
                            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { if k == 0 { textW = $0 } }
                        if run { Rectangle().frame(width: 3, height: 3).opacity(0.55).padding(.horizontal, 6) }
                    }
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { if k == 0 { unit = $0 } }
                }
            }
            .offset(x: unit > 0 ? -CGFloat(t.truncatingRemainder(dividingBy: Double(unit))) : 0)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { boxW = $0 }
        .clipped()
        .mask(LinearGradient(stops: !long ? [.init(color: .black, location: 0), .init(color: .black, location: 1)]
                                : run ? [.init(color: .clear, location: 0), .init(color: .black, location: 0.06), .init(color: .black, location: 0.86), .init(color: .clear, location: 1)]
                                : [.init(color: .black, location: 0.86), .init(color: .clear, location: 1)],
                             startPoint: .leading, endPoint: .trailing))
        .onChange(of: run) { if $1 { start = Date() } }
    }
}
