import SwiftUI

/// Wisselen tussen de zwoegbank en de mailmodus (ontwerp "Wisselen tussen Zwoegbank en Mail"): elk onderdeel schuift
/// apart, met een kleine vertraging na het vorige. Naar de mail schuift alles naar links (links eerst) en komt de mail
/// van rechts; terug naar rechts (rechts eerst). De binnenkomende kant begint twee stapjes later.
enum ScreenSwap {
    static let duration = 0.42
    static let stagger = 0.045
    static let curve = Animation.timingCurve(0.32, 0.72, 0, 1, duration: duration)
    /// Tot het laatste onderdeel er is: hooguit zeven stapjes vertraging plus de beweging zelf.
    static let total = duration + stagger * 7
}

enum SwapSide { case bank, mail }

private struct SwapDistanceKey: EnvironmentKey { static let defaultValue: CGFloat = 1600 }

extension EnvironmentValues {
    /// Hoe ver een onderdeel wegschuift: de breedte van het venster.
    var swapDistance: CGFloat {
        get { self[SwapDistanceKey.self] }
        set { self[SwapDistanceKey.self] = newValue }
    }
}

private struct SwapSlide: ViewModifier {
    let side: SwapSide
    /// Plaats van links naar rechts (0 = meest links) en het aantal plaatsen aan deze kant.
    let index: Int
    let count: Int
    @Environment(\.swapDistance) private var distance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let store = MailModeStore.shared
        // Weggezwiept (een mail slepen) zwiept de mail als geheel weg en komt de zwoegbank terug.
        let toMail = side == .mail ? store.isSlidIn : store.isSlidIn && !store.isReceded
        let shown = side == .mail ? toMail : !toMail
        let step = toMail ? index : count - 1 - index
        let order = step + (shown ? 2 : 0)
        // Alleen het getekende beeld verschuiven (`transformEffect`, geen `offset`: dat rekent elk beeld de layout van
        // het hele venster opnieuw uit). Geen doorzichtigheid: op grote onderdelen kost dat elk beeld te veel.
        // Met "Verminder beweging" vervagen in plaats van schuiven.
        content
            .modifier(SlideX(x: shown || reduceMotion ? 0 : (side == .bank ? -distance : distance)))
            .opacity(shown || !reduceMotion ? 1 : 0)
            .animation(ScreenSwap.curve.delay(Double(order) * ScreenSwap.stagger), value: toMail)
    }
}

/// Verschuift alleen het getekende beeld; animeerbaar, zodat SwiftUI per beeld alleen dit getal bijwerkt.
private struct SlideX: ViewModifier, Animatable {
    var x: CGFloat
    var animatableData: CGFloat {
        get { x }
        set { x = newValue }
    }

    func body(content: Content) -> some View {
        content.transformEffect(CGAffineTransform(translationX: x, y: 0))
    }
}

extension View {
    func swapSlide(_ side: SwapSide, index: Int, of count: Int) -> some View {
        modifier(SwapSlide(side: side, index: index, count: count))
    }
}

private struct SwapBackdrop: ViewModifier {
    func body(content: Content) -> some View {
        let shown = MailModeStore.shared.isSlidIn
        // Het vlak van de mail komt pas als de zwoegbank weggeschoven is, en gaat meteen weg bij het terugschuiven.
        content
            .opacity(shown ? 1 : 0)
            .animation(shown ? .easeOut(duration: 0.12).delay(ScreenSwap.stagger * 2 + ScreenSwap.duration * 0.6)
                             : .easeOut(duration: 0.1), value: shown)
    }
}

extension View {
    /// Achtergrond en rand van de mailmodus: alleen als de mail helemaal in beeld is.
    func swapBackdrop() -> some View { modifier(SwapBackdrop()) }
}
