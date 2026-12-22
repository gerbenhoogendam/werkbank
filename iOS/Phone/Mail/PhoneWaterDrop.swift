import SwiftUI
import UIKit

/// Glas op de iPhone: een open mail die je archiveert wordt vastgelegd zoals hij stond en zakt door het water net boven
/// de tabbalk (`Waterlanding`, dezelfde als op de Mac); eronder staat dan al de lijst of de volgende mail. De val
/// speelt in een eigen doorzichtig venster boven de app, zodat de opname van wat eronder ligt hem niet bevat.
@MainActor
enum PhoneWaterDrop {
    private static var overlay: UIWindow?

    static var isOn: Bool { Ph.isGlas && !UIAccessibility.isReduceMotionEnabled }

    /// Legt `frame` (in het venster) vast en laat het zakken; `then` sluit of wisselt het scherm eronder.
    static func sink(_ frame: CGRect, then: () -> Void) {
        guard isOn, let window = keyWindow(), let scene = window.windowScene, frame.width > 1, frame.height > 1,
              let image = snapshot(frame, of: window) else { return then() }
        overlay?.isHidden = true
        let layer = UIWindow(windowScene: scene)
        layer.frame = window.bounds
        layer.windowLevel = window.windowLevel + 1
        layer.isUserInteractionEnabled = false
        // Het oppervlak ligt net boven de tabbalk: daar houdt de laag op.
        let height = PhFold.tabBarTop.flatMap { $0 > 0 ? $0 : nil } ?? window.bounds.height
        let host = UIHostingController(rootView: PhoneWaterView(image: image, frame: frame,
                                                                size: CGSize(width: window.bounds.width, height: height),
                                                                capture: { [weak window] rect in
                                                                    window.flatMap { snapshot(rect, of: $0) }
                                                                }, done: { [weak layer] in finished(layer) }))
        host.view.backgroundColor = .clear
        layer.rootViewController = host
        layer.isHidden = false
        overlay = layer
        then()
    }

    private static func finished(_ layer: UIWindow?) {
        guard let layer, layer === overlay else { return }
        layer.isHidden = true
        overlay = nil
    }

    /// De val die nu speelt, voor `settled`.
    static var current: UIWindow? { overlay }

    /// Wacht tot het water van deze val stil is, of tot een volgende mail zakt.
    static func settled(_ drop: UIWindow?) async {
        while let drop, drop === overlay { try? await Task.sleep(for: .milliseconds(50)) }
    }

    private static func keyWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
    }

    /// Een stuk van het venster zoals het nu getekend is.
    static func snapshot(_ rect: CGRect, of window: UIWindow) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = window.screen.scale
        let image = UIGraphicsImageRenderer(bounds: CGRect(origin: .zero, size: rect.size), format: format).image { _ in
            window.drawHierarchy(in: window.bounds.offsetBy(dx: -rect.minX, dy: -rect.minY), afterScreenUpdates: false)
        }
        return image.cgImage
    }
}

private struct PhoneWaterView: View {
    let image: CGImage
    let frame: CGRect
    let size: CGSize
    let capture: (CGRect) -> CGImage?
    let done: () -> Void
    /// Eerst zonder ondergrond (het scherm eronder wisselt nog); vlak voor de val met wat er dan ligt.
    @State private var landing: Waterlanding?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let landing {
                TimelineView(.animation) { _ in
                    let t = CACurrentMediaTime() - landing.start
                    let boven = landing.oppervlak - landing.kaart.minY
                    ZStack(alignment: .topLeading) {
                        Watergolf(landing: landing, t: t)
                        Image(decorative: image, scale: UIScreen.main.scale)
                            .resizable()
                            .frame(width: frame.width, height: frame.height)
                            .clipShape(RoundedRectangle(cornerRadius: PhSize.card, style: .continuous))
                            .shadow(color: .black.opacity(0.16), radius: 16, y: 8)
                            .offset(x: frame.minX, y: frame.minY + landing.dy(t))
                            // Het masker staat vast: wat onder het oppervlak komt is weg.
                            .mask(alignment: .topLeading) {
                                VStack(spacing: 0) {
                                    Rectangle().frame(height: max(0, boven + 80 * landing.k - 3))
                                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                                        .frame(height: 3)
                                }
                                .frame(width: size.width)
                                .offset(y: frame.minY - 80 * landing.k)
                            }
                    }
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .task {
            let start = CACurrentMediaTime()
            guard let first = Waterlanding(kaart: frame, in: size, start: start, opname: { _ in nil }) else {
                return done()
            }
            landing = first
            PhSounds.play(PhSounds.splash, hittingWaterAfter: first.contact)
            // Het scherm eronder is dan klaar met wisselen: nu pas de ondergrond voor de rimpel.
            try? await Task.sleep(for: .seconds(max(0, first.contact - 0.06)))
            landing = Waterlanding(kaart: frame, in: size, start: start, opname: capture) ?? first
            try? await Task.sleep(for: .seconds(max(0, first.einde - (CACurrentMediaTime() - start))))
            done()
        }
    }
}
