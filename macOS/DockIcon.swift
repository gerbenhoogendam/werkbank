import AppKit

/// Het icoon in het Dock: Papier, Limoen of Oranje. macOS laat een app alleen het Dock-icoon wisselen terwijl hij
/// draait; Finder, Launchpad en de app-wisselaar tonen het app-icoon (Papier). Ook Papier wordt hier gezet: het Dock
/// houdt anders soms een oud icoon uit de cache van macOS vast.
enum DockIcon: String, CaseIterable, Identifiable {
    case papier, limoen, oranje, blauw, donker

    static let key = "dockIcon"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .papier: "Papier"
        case .limoen: "Limoen"
        case .oranje: "Oranje"
        case .blauw: "Blauw"
        case .donker: "Donker"
        }
    }

    private var imageName: String {
        switch self {
        case .papier: "DockIconPapier"
        case .limoen: "DockIconLimoen"
        case .oranje: "DockIconOranje"
        case .blauw: "DockIconBlauw"
        case .donker: "DockIconDonker"
        }
    }

    /// In Glas het eigen icoon, licht of donker zoals de app staat; anders je keuze in Voorkeuren.
    @MainActor
    /// `dark`: zoals het venster staat (SwiftUI weet het eerder dan `NSApp.effectiveAppearance`).
    static func applyStored(dark: Bool? = nil) {
        if ThemeStore.shared.look == .glas {
            let dark = dark ?? (NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
            NSApp.applicationIconImage = NSImage(named: dark ? "DockIconGlasDonker" : "DockIconGlasLicht")
            return
        }
        let stored = DockIcon(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .papier
        stored.apply()
    }

    /// De teller met ongelezen mail blijft staan.
    @MainActor
    func apply() {
        NSApp.applicationIconImage = NSImage(named: imageName)
    }
}
