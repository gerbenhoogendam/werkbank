import SwiftUI
import UIKit

/// Glas: een verstuurde mail of nieuwe afspraak vliegt als afbeelding de diepte in tot een punt iets boven het midden
/// van het scherm; daar loopt één drukgolf door de inhoud (`Verzendvlucht`). In een eigen venster boven de app dat geen
/// aanrakingen onderschept.
@MainActor
enum PhSendFlight {
    /// De kaart van het open opstelscherm (`PhFlipIn`), in schermcoördinaten.
    static var card: CGRect = .zero
    private static var startedAt: CFTimeInterval = -10
    private static var overlays: [UIWindow] = []

    /// Er is net een vlucht begonnen: het opstelscherm sluit zonder eigen animatie.
    static var isFresh: Bool { CACurrentMediaTime() - startedAt < 0.3 }

    /// Leg de kaart vast vóór het scherm sluit. `false`: geen vlucht; het sluit dan zoals altijd.
    @discardableResult
    static func start() -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard Ph.isGlas, let scene = scenes.first(where: { $0.activationState == .foregroundActive }),
              let window = scene.windows.first(where: \.isKeyWindow) else { return false }
        let rect = card.intersection(window.bounds).integral
        guard rect.width > 1, rect.height > 1, let piece = image(of: window, rect: rect) else { return false }

        let target = Verzendvlucht.doel(in: window.bounds.size)
        let centre = CGPoint(x: target.centrum.x.rounded(), y: target.centrum.y.rounded())
        let reach = (target.straal + 16).rounded(.up)
        let patch = CGRect(x: centre.x - reach, y: centre.y - reach, width: reach * 2, height: reach * 2)
        let calm = UIAccessibility.isReduceMotionEnabled
        let images = Verzendbeelden(stuk: piece)
        let start = CACurrentMediaTime()
        startedAt = start

        let overlay = UIWindow(windowScene: scene)
        overlay.frame = window.frame
        overlay.windowLevel = .statusBar
        overlay.backgroundColor = .clear
        overlay.isUserInteractionEnabled = false
        let host = UIHostingController(rootView: Verzendvlucht(
            beelden: images, paneel: rect, plek: patch, centrum: centre, straal: target.straal,
            hoekstraal: PhSize.pane, start: start, rustig: calm).ignoresSafeArea())
        host.view.backgroundColor = .clear
        overlay.rootViewController = host
        overlay.isHidden = false
        overlays.append(overlay)

        Task { @MainActor in
            if calm {
                try? await Task.sleep(for: .seconds(Verzendvlucht.rustigeDuur + 0.03))
            } else {
                try? await Task.sleep(for: .seconds(Verzendpad.inslag - 0.07))
                // De golf vervormt een afbeelding van wat er nu ligt; die wordt bijgehouden zolang de golf loopt.
                let size = window.bounds.size
                while CACurrentMediaTime() - start < Verzendpad.duur, window.bounds.size == size {
                    images.plek = image(of: window, rect: patch)
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
            overlay.isHidden = true
            overlays.removeAll { $0 === overlay }
        }
        return true
    }

    /// Een stuk van het venster zoals het nu getekend is; de vlucht zelf staat in een ander venster.
    private static func image(of window: UIWindow, rect: CGRect) -> CGImage? {
        UIGraphicsImageRenderer(bounds: rect).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }.cgImage
    }
}
