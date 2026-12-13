import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Achtergrond van het venster in Glas: geen, of een van vier verlopen in het oranje van de app (canvas "Achtergrond").
/// De ruimte tussen de panelen toont het verloop; de panelen laten het een beetje door.
enum WindowGradient: String, CaseIterable, Identifiable {
    case geen, ochtend, gloed, abrikoos, nevel
    /// Een eigen afbeelding (Voorkeuren › Weergave), als kopie bewaard in Application Support.
    case eigen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .geen: "Geen"
        case .ochtend: "Ochtend"
        case .gloed: "Gloed"
        case .abrikoos: "Abrikoos"
        case .nevel: "Nevel"
        case .eigen: "Eigen"
        }
    }

    /// Het gekozen verloop; alleen in Glas.
    static var current: WindowGradient {
        guard ThemeStore.shared.look == .glas else { return .geen }
        return WindowGradient(rawValue: UserDefaults.standard.string(forKey: SettingsKey.windowGradient) ?? "") ?? .geen
    }

    /// Waar de eigen afbeelding staat (alleen op deze computer; voorkeuren gaan wel naar iCloud Drive).
    static var wallpaperURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Werkbank", isDirectory: true).appendingPathComponent("achtergrond")
    }

    /// Kopieert de gekozen afbeelding naar `wallpaperURL`; false als het geen afbeelding is.
    @MainActor @discardableResult
    static func storeWallpaper(from source: URL) -> Bool {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: source), PlatformImage(data: data) != nil else { return false }
        do {
            try FileManager.default.createDirectory(at: wallpaperURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try data.write(to: wallpaperURL, options: .atomic)
        } catch { return false }
        WallpaperCache.image = nil
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: SettingsKey.wallpaperVersion)
        return true
    }

    /// Een paneel boven het verloop laat het een beetje door.
    static func pane(_ color: Color) -> Color { current == .geen ? color : color.opacity(0.6) }

    /// Mat glas: het verloop of de afbeelding wazig door het paneel heen, zodat de tekst erop leesbaar blijft.
    @ViewBuilder static func paneBackground(_ color: Color) -> some View {
        if current == .geen {
            color
        } else {
            ZStack {
                Rectangle().fill(.regularMaterial)
                color.opacity(0.55)
            }
        }
    }

    /// Wat binnen zo'n paneel nog een eigen vlak tekent, laat het paneel het werk doen.
    static func inner(_ color: Color) -> Color { current == .geen ? color : .clear }
}

/// De eigen afbeelding één keer inlezen, niet bij elke tekenronde.
@MainActor
enum WallpaperCache {
    static var image: PlatformImage?

    static func load() -> PlatformImage? {
        if let image { return image }
        guard let data = try? Data(contentsOf: WindowGradient.wallpaperURL) else { return nil }
        image = PlatformImage(data: data)
        return image
    }
}

private func hex(_ v: UInt32, _ a: Double = 1) -> Color {
    Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
          blue: Double(v & 0xFF) / 255, opacity: a)
}

/// Het verloop zelf, over de hele vlakte. `base` is de vensterkleur van het thema.
struct WindowGradientView: View {
    let gradient: WindowGradient
    var base: Color = ThingsColor.window
    @Environment(\.colorScheme) private var scheme
    @AppStorage(SettingsKey.wallpaperOpacity) private var wallpaperOpacity = 1.0

    var body: some View {
        let dark = scheme == .dark
        let orange = { (a: Double) in hex(0xFF6801, a) }
        ZStack {
            base
            switch gradient {
            case .geen:
                EmptyView()
            case .eigen:
                if let image = WallpaperCache.load() {
                    Color.clear.overlay {
                        #if os(macOS)
                        Image(nsImage: image).resizable().scaledToFill()
                        #else
                        Image(uiImage: image).resizable().scaledToFill()
                        #endif
                    }
                    .clipped()
                    .opacity(wallpaperOpacity)
                }
            case .ochtend:
                LinearGradient(stops: dark
                    ? [.init(color: hex(0x2A1406), location: 0), .init(color: hex(0x170C05), location: 0.4),
                       .init(color: hex(0x170C05, 0), location: 0.78)]
                    : [.init(color: hex(0xFFE9D8), location: 0), .init(color: hex(0xFFF4EC), location: 0.38),
                       .init(color: hex(0xFFF4EC, 0), location: 0.75)],
                    startPoint: UnitPoint(x: 0.37, y: 0), endPoint: UnitPoint(x: 0.63, y: 1))
            case .gloed:
                EllipticalGradient(stops: [.init(color: orange(0.30), location: 0),
                                           .init(color: orange(dark ? 0.08 : 0.10), location: 0.4),
                                           .init(color: orange(0), location: 0.7)],
                                   center: .bottomTrailing, startRadiusFraction: 0, endRadiusFraction: 1.2)
            case .abrikoos:
                LinearGradient(colors: dark ? [hex(0x4A2309), hex(0x2B1407), hex(0x160B05), hex(0x0D0806)]
                                            : [hex(0xFFD7B8), hex(0xFFE8D6), hex(0xFFF5EE), hex(0xFFFAF6)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            case .nevel:
                (dark ? hex(0x0B0907) : hex(0xFFF8F3))
                EllipticalGradient(colors: [dark ? hex(0xFF781E, 0.30) : hex(0xFF8C3C, 0.34), orange(0)],
                                   center: UnitPoint(x: 0.12, y: 0.08), startRadiusFraction: 0, endRadiusFraction: 0.65)
                EllipticalGradient(colors: [orange(0.22), orange(0)],
                                   center: UnitPoint(x: 0.92, y: 0.88), startRadiusFraction: 0, endRadiusFraction: 0.6)
            }
        }
    }
}
