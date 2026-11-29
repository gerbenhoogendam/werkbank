import SwiftUI
import UIKit

// Klapanimaties (ontwerp: video "klapanimatie"). Wisselen tussen Mail, Agenda, Tijd en Board: het huidige scherm klapt
// naar achter, het nieuwe staat er al. Iets nieuws maken (mail, afspraak, tijd, taak): het opstelscherm klapt van
// achter naar voren; sluiten klapt het weer naar achter.

/// Een foto van het scherm die naar achter klapt (scharnier onderaan). Alles eronder is dan al het nieuwe scherm.
@MainActor
enum PhFold {
    /// De bovenkant van de tabbalk in schermpunten (gezet door `PhTabBar`); wat eronder ligt klapt niet mee.
    static var tabBarTop: CGFloat?

    static let duration: TimeInterval = 0.3

    /// - Parameter bottom: tot waar de foto loopt (de tabbalk blijft staan); nil = het hele scherm.
    static func foldAway(above bottom: CGFloat? = nil) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.filter { $0.activationState == .foregroundActive }.flatMap(\.windows)
            + scenes.flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first(where: { !$0.isHidden }),
              window.bounds.width > 0, window.bounds.height > 0 else { return }
        // Een gewone afbeelding van wat er nu staat (geen live kopie van het venster).
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        let snapshot = UIImageView(image: image)
        // Een onzinnige maat van de tabbalk (nog niet gemeten, of 0) betekent: het hele scherm.
        let measured = bottom.flatMap { $0 > window.bounds.height * 0.5 ? $0 : nil }
        let height = min(measured ?? window.bounds.height, window.bounds.height)
        let clip = UIView(frame: CGRect(x: 0, y: 0, width: window.bounds.width, height: height))
        clip.clipsToBounds = true
        clip.isUserInteractionEnabled = false
        snapshot.frame = window.bounds
        clip.addSubview(snapshot)
        let shade = UIView(frame: clip.bounds)
        shade.backgroundColor = .black
        shade.alpha = 0
        clip.addSubview(shade)
        // Scharnier onderaan; het perspectief van het filmpje: 1100 punten, gezien vanaf het scharnier.
        clip.layer.anchorPoint = CGPoint(x: 0.5, y: 1)
        clip.layer.position = CGPoint(x: window.bounds.midX, y: height)
        var start = CATransform3DIdentity
        start.m34 = -1 / 1100
        var end = CATransform3DRotate(start, 88 * .pi / 180, 1, 0, 0)
        end = CATransform3DTranslate(end, 0, 0, -40)
        window.addSubview(clip)

        // Expliciet met Core Animation (niet `UIView.animate`, dat de 3D-draai van een laag niet altijd animeert en
        // hem dan meteen op 88° zet: onzichtbaar). Kubisch versnellend, 0,3 s, zoals in het filmpje.
        CATransaction.begin()
        CATransaction.setCompletionBlock { clip.removeFromSuperview() }
        let turn = CABasicAnimation(keyPath: "transform")
        turn.fromValue = NSValue(caTransform3D: start)
        turn.toValue = NSValue(caTransform3D: end)
        let dark = CABasicAnimation(keyPath: "opacity")
        dark.fromValue = 0
        dark.toValue = 0.55
        for animation in [turn, dark] {
            animation.duration = duration
            animation.timingFunction = easeInCubic
            animation.fillMode = .forwards
            animation.isRemovedOnCompletion = false
        }
        clip.layer.transform = end
        clip.layer.add(turn, forKey: "fold")
        shade.layer.opacity = 0.55
        shade.layer.add(dark, forKey: "fold")
        CATransaction.commit()
    }

    /// x³ (de "ease in" van het filmpje).
    static let easeInCubic = CAMediaTimingFunction(controlPoints: 0.32, 0, 0.67, 0)
}

/// Sluiten van een opstelscherm met de klap terug (`phFlipCover`). Opstelschermen roepen dit aan in plaats van
/// `dismiss`; buiten `phFlipCover` (bijvoorbeeld als gewoon blad) is het nil en sluiten ze zoals altijd.
struct PhCloseAction {
    let run: () -> Void
    func callAsFunction() { run() }
}

private struct PhCloseKey: EnvironmentKey {
    static let defaultValue: PhCloseAction? = nil
}

extension EnvironmentValues {
    var phClose: PhCloseAction? {
        get { self[PhCloseKey.self] }
        set { self[PhCloseKey.self] = newValue }
    }
}

/// Het opstelscherm als kaart die van achter naar voren klapt (scharnier onderaan, 0,34 s met een klein naveren),
/// met het scherm erachter gedimd. Sluiten klapt alleen de kaart terug (0,3 s, versnellend) en het dimmen trekt weg;
/// daarna gaat het scherm zonder animatie dicht. Omlaag trekken aan het greepje bovenaan sluit ook.
struct PhFlipIn<Content: View>: View {
    let closing: Bool
    let close: () -> Void
    let closed: () -> Void
    @ViewBuilder var content: () -> Content
    @State private var up = false

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Ph.shade.opacity(up ? 0.35 : 0).ignoresSafeArea()
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(PhPaper())
                    .overlay(alignment: .top) { Rectangle().fill(Ph.bar).frame(height: 2) }
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14))
                    .overlay(alignment: .top) { grabber }
                    .padding(.top, 8)
                    .ignoresSafeArea(edges: .bottom)
                    // Perspectief als in het filmpje (1100 punten): SwiftUI rekent relatief tot de grootste maat.
                    .rotation3DEffect(.degrees(up ? 0 : 90), axis: (x: 1, y: 0, z: 0), anchor: .bottom,
                                      perspective: max(proxy.size.height, proxy.size.width, 1) / 1100)
            }
        }
        .onAppear {
            // Van achter naar voren met een klein naveren ("back", 0,34 s).
            withAnimation(.timingCurve(0.34, 1.4, 0.64, 1, duration: 0.34)) { up = true }
        }
        .onChange(of: closing) { _, isClosing in
            guard isClosing else { return }
            withAnimation(.timingCurve(0.32, 0, 0.67, 0, duration: PhFold.duration)) {
                up = false
            } completion: {
                closed()
            }
        }
    }

    private var grabber: some View {
        Capsule()
            .fill(Ph.line)
            .frame(width: 38, height: 5)
            .padding(.top, 6)
            .frame(maxWidth: .infinity, minHeight: 22, alignment: .top)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 10).onEnded { value in
                if value.translation.height > 70 { close() }
            })
            .accessibilityHidden(true)
    }
}

/// Toont een opstelscherm met de klap (`PhFlipIn`) in plaats van als blad. Sluiten (de knop in het scherm, `dismiss`
/// of het item op nil) klapt het weer naar achter.
private struct PhFlipCover<Item: Identifiable, CoverContent: View>: ViewModifier {
    @Binding var item: Item?
    var onDismiss: (() -> Void)?
    let cover: (Item) -> CoverContent
    @State private var shown: Item?
    @State private var closing = false

    func body(content: Content) -> some View {
        content
            .onChange(of: item?.id) { _, _ in sync() }
            .onAppear { sync() }
            .fullScreenCover(item: Binding(get: { shown }, set: { value in
                if value == nil { close() }
            }), onDismiss: onDismiss) { value in
                PhFlipIn(closing: closing, close: close, closed: finish) {
                    cover(value)
                        .environment(\.phClose, PhCloseAction(run: close))
                }
                .presentationBackground(.clear)
            }
    }

    private func sync() {
        if let item {
            guard shown?.id != item.id else { return }
            closing = false
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { shown = item }
        } else if shown != nil {
            close()
        }
    }

    /// De kaart klapt terug; `finish` haalt daarna het scherm weg.
    private func close() {
        guard shown != nil, !closing else { return }
        closing = true
    }

    private func finish() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { shown = nil }
        closing = false
        if item != nil { item = nil }
    }
}

/// Een ja/nee als item voor `phFlipCover(isPresented:)`.
private struct PhFlipToken: Identifiable {
    let id = 0
}

extension View {
    func phFlipCover<Item: Identifiable, C: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                                  @ViewBuilder content: @escaping (Item) -> C) -> some View {
        modifier(PhFlipCover(item: item, onDismiss: onDismiss, cover: content))
    }

    func phFlipCover<C: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
                              @ViewBuilder content: @escaping () -> C) -> some View {
        let token = Binding<PhFlipToken?>(get: { isPresented.wrappedValue ? PhFlipToken() : nil },
                                         set: { isPresented.wrappedValue = $0 != nil })
        return modifier(PhFlipCover(item: token, onDismiss: onDismiss, cover: { _ in content() }))
    }
}
