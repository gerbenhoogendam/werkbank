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

    @Environment(\.mailMode) private var store

    func body(content: Content) -> some View {
        // Weggezwiept (een mail slepen) zwiept de mail als geheel weg en komt de zwoegbank terug.
        let toMail = side == .mail ? store.isSlidIn : store.isSlidIn && !store.isReceded
        let shown = side == .mail ? toMail : !toMail
        let step = toMail ? index : count - 1 - index
        let order = step + (shown ? 2 : 0)
        // Alleen het getekende beeld verschuiven (`SlideX`, geen `offset`: dat rekent elk beeld de layout van het hele
        // venster opnieuw uit). Geen doorzichtigheid: op grote onderdelen kost dat elk beeld te veel.
        // Met "Verminder beweging" vervagen in plaats van schuiven.
        content
            .modifier(SlideX(x: shown || reduceMotion ? 0 : (side == .bank ? -distance : distance)).ignoredByLayout())
            .opacity(shown || !reduceMotion ? 1 : 0)
            .animation(ScreenSwap.curve.delay(Double(order) * ScreenSwap.stagger), value: toMail)
    }
}

/// Verschuift alleen het getekende beeld; animeerbaar, zodat SwiftUI per beeld alleen dit getal bijwerkt. Altijd met
/// `ignoredByLayout()`: anders ziet alles wat zijn plek volgt (lijsten, glazen knoppen, de maten voor het slepen) elk
/// beeld een nieuwe plek en rekent het zich opnieuw uit.
struct SlideX: GeometryEffect {
    var x: CGFloat
    var animatableData: CGFloat {
        get { x }
        set { x = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: x, y: 0))
    }
}

extension View {
    func swapSlide(_ side: SwapSide, index: Int, of count: Int) -> some View {
        modifier(SwapSlide(side: side, index: index, count: count))
    }
}

private struct SwapBackdrop: ViewModifier {
    @Environment(\.mailMode) private var store

    func body(content: Content) -> some View {
        let shown = store.isSlidIn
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

// MARK: - Een week (of dag) verder of terug

/// Dezelfde beweging als het wisselen tussen zwoegbank en mail: de dagen en afspraken schuiven er los uit (elk met een
/// eigen vertraging en snelheid), daarna schuift de nieuwe week er van de andere kant in.
struct WeekSlide: Equatable {
    enum Phase { case rest, out, before }
    var phase = Phase.rest
    /// 1 = vooruit (alles naar links), -1 = terug.
    var direction: CGFloat = 1
    var distance: CGFloat = 1200
    /// Tijden en vertragingen maal dit; 0,5 = twee keer zo snel (naar een week via de tijdlijn).
    var pace = 1.0

    static let outDuration = 0.24
    /// Tot het laatste onderdeel weg is.
    var outTotal: Double { (Self.outDuration * 1.15 + ScreenSwap.stagger * 6) * pace }
}

/// De stand van de weekbeweging als object in de omgeving: alleen de bewegende onderdelen (`WeekSlideItem`) lezen hem.
/// Stond hij als waarde in de agenda, dan rekende elke fase (wegschuiven, wissel, inschuiven) de hele agenda opnieuw
/// door, net op het moment dat een beweging begon.
@MainActor @Observable final class WeekSlideState {
    var slide = WeekSlide()
}

extension EnvironmentValues {
    @Entry var weekSlide: WeekSlideState? = nil
    /// De mailmodus van dit venster (elk venster heeft er een); zonder venster die van het venster dat voor staat.
    var mailMode: MailModeStore {
        get { self[MailModeKey.self] ?? MainActor.assumeIsolated { MailModeStore.shared } }
        set { self[MailModeKey.self] = newValue }
    }
}

private struct WeekSlideItem: ViewModifier {
    /// Plaats van links naar rechts (de kolom) en een los getal per onderdeel, voor een eigen snelheid.
    let column: Int
    let seed: Int
    @Environment(\.weekSlide) private var state
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let slide = state?.slide ?? WeekSlide()
        let jitter = abs(seed) % 3
        let speed = 0.85 + Double(abs(seed / 3) % 5) * 0.075
        // Wie voorop loopt gaat eerst: vooruit de linkerkant, terug de rechterkant.
        let step = Double((slide.direction > 0 ? column : 6 - column) + jitter)
        let x: CGFloat = switch slide.phase {
        case .rest: 0
        case .out: -slide.direction * slide.distance
        case .before: slide.direction * slide.distance
        }
        let animation: Animation? = switch slide.phase {
        case .before: nil
        case .out: .timingCurve(0.5, 0, 0.9, 0.6, duration: WeekSlide.outDuration * speed * slide.pace)
            .delay(step * ScreenSwap.stagger * 0.6 * slide.pace)
        case .rest: .timingCurve(0.32, 0.72, 0, 1, duration: ScreenSwap.duration * speed * slide.pace)
            .delay(step * ScreenSwap.stagger * slide.pace)
        }
        content
            .modifier(SlideX(x: reduceMotion ? 0 : x).ignoredByLayout())
            .opacity(reduceMotion && slide.phase != .rest ? 0 : 1)
            .animation(animation, value: slide.phase)
    }
}

extension View {
    func weekSlide(column: Int, seed: Int = 0) -> some View {
        modifier(WeekSlideItem(column: column, seed: seed))
    }
}

private struct MailModeKey: EnvironmentKey {
    static let defaultValue: MailModeStore? = nil
}
