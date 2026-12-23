import SwiftUI
import UIKit

// Klapanimaties (ontwerp: video "klapanimatie"). Wisselen tussen Mail, Agenda, Tijd en Board: het huidige scherm klapt
// naar achter, het nieuwe staat er al. Iets nieuws maken (mail, afspraak, tijd, taak): het opstelscherm klapt van
// achter naar voren; sluiten klapt het weer naar achter.

/// Een foto van het scherm die naar achter klapt (scharnier onderaan). Alles eronder is dan al het nieuwe scherm.
/// De foto staat in de SwiftUI-weergave zelf (`PhFoldOverlay` in `RootView`), niet los op het venster: zo lag hij
/// eerst, en op de telefoon verscheen hij niet (opname 29 nov, 37c6c75 en 915f7fb).
@MainActor
enum PhFold {
    /// De bovenkant van de tabbalk in schermpunten (gezet door `PhTabBar`); wat eronder ligt klapt niet mee.
    static var tabBarTop: CGFloat?
    /// Het venster waarin de app staat (gezet door `PhWindowReader`).
    static weak var window: UIWindow?

    static let duration: TimeInterval = 0.3

    /// - Parameter bottom: tot waar de foto loopt (de tabbalk blijft staan); nil = het hele scherm.
    static func foldAway(above bottom: CGFloat? = nil) {
        guard let window = window ?? fallbackWindow, window.bounds.width > 0, window.bounds.height > 0 else { return }
        // Een afbeelding van wat er nu staat, voordat het nieuwe scherm getekend wordt.
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        // Een onzinnige maat van de tabbalk (nog niet gemeten, of 0) betekent: het hele scherm.
        let measured = bottom.flatMap { $0 > window.bounds.height * 0.5 ? $0 : nil }
        let height = min(measured ?? window.bounds.height, window.bounds.height)
        PhFoldState.shared.fold = PhFoldState.Fold(image: image, height: height, size: window.bounds.size)
    }

    private static var fallbackWindow: UIWindow? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        return windows.first(where: \.isKeyWindow) ?? windows.first(where: { !$0.isHidden })
    }
}

/// De foto die op dit moment wegklapt.
@Observable
@MainActor
final class PhFoldState {
    static let shared = PhFoldState()

    struct Fold: Identifiable {
        let id = UUID()
        let image: UIImage
        let height: CGFloat
        let size: CGSize
    }

    var fold: Fold?
}

/// Bovenop de inhoud in `RootView`: de foto die naar achter klapt.
struct PhFoldOverlay: View {
    private let state = PhFoldState.shared

    var body: some View {
        if let fold = state.fold {
            PhFoldingImage(fold: fold).id(fold.id)
        }
    }
}

/// Zoals in het filmpje: rotateX 0 → 88° om de onderrand, perspectief 1100 punten, 0,3 s versnellend (x³), en de
/// foto wordt donkerder (0 → 0,55). In Glas klapt er niets: het vorige scherm vervaagt terwijl het iets groeit
/// (`PhLeavingImage`).
private struct PhFoldingImage: View {
    let fold: PhFoldState.Fold
    @State private var progress = 0.0

    var body: some View {
        if Ph.isGlas { PhLeavingImage(fold: fold) } else { folding }
    }

    private var folding: some View {
        Image(uiImage: fold.image)
            .resizable()
            .frame(width: fold.size.width, height: fold.size.height)
            .frame(width: fold.size.width, height: fold.height, alignment: .top)
            .clipped()
            .overlay(Color.black.opacity(0.55 * progress))
            .rotation3DEffect(.degrees(88 * progress), axis: (x: 1, y: 0, z: 0), anchor: .bottom,
                              perspective: max(fold.height, fold.size.width) / 1100)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                withAnimation(.timingCurve(0.32, 0, 0.67, 0, duration: PhFold.duration)) {
                    progress = 1
                } completion: {
                    if PhFoldState.shared.fold?.id == fold.id { PhFoldState.shared.fold = nil }
                }
            }
    }
}

/// Glas: het vorige scherm gaat zoals een vlak van glas gaat (liquidglass.onemorethink.dev, Toast en Dialog): in een
/// zevende seconde vervaagt het, onscherp en iets groter; het nieuwe scherm staat er al onder.
private struct PhLeavingImage: View {
    let fold: PhFoldState.Fold
    @State private var gone = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(uiImage: fold.image)
            .resizable()
            .frame(width: fold.size.width, height: fold.size.height)
            .frame(width: fold.size.width, height: fold.height, alignment: .top)
            .clipped()
            .scaleEffect(gone && !reduceMotion ? 1.03 : 1)
            .blur(radius: gone && !reduceMotion ? 10 : 0)
            .opacity(gone ? 0 : 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                withAnimation(PhMotion.leave) {
                    gone = true
                } completion: {
                    if PhFoldState.shared.fold?.id == fold.id { PhFoldState.shared.fold = nil }
                }
            }
    }
}

/// Glas: het scherm waar je naartoe wisselt komt iets groter binnen en zakt op zijn plek (zoals wat er op een vlak
/// van glas verschijnt). Buiten Glas doet dit niets: daar klapt het vorige scherm weg.
struct PhArriving<Value: Equatable>: ViewModifier {
    let value: Value
    @State private var settle = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(1 + 0.03 * (1 - settle))
            .onChange(of: value) { _, _ in
                guard Ph.isGlas, !reduceMotion else { return }
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { settle = 0 }
                Task { @MainActor in
                    withAnimation(PhMotion.arrive) { settle = 1 }
                }
            }
    }
}

/// Legt het venster van de app vast voor `PhFold` (de foto wordt van precies dit venster gemaakt).
struct PhWindowReader: UIViewRepresentable {
    final class Probe: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window {
                PhFold.window = window
                PhThemeStore.shared.followSystem()
                if !(window.gestureRecognizers ?? []).contains(where: { $0 is PhTouchProbe }) {
                    window.addGestureRecognizer(PhTouchProbe())
                }
            }
        }
    }

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        return probe
    }

    func updateUIView(_ uiView: Probe, context: Context) {}
}

/// Onthoudt waar het laatst getikt is (in vensterpunten), zodat in Glas een opstelscherm uit de knop kan groeien.
/// Herkent zelf niets: het faalt meteen en stoort geen andere aanraking.
final class PhTouchProbe: UIGestureRecognizer {
    static var lastTouch: CGPoint?

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first { Self.lastTouch = touch.location(in: nil) }
        state = .failed
    }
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
    /// Glas: het hele blad volgt de vinger omlaag (niet alleen het greepje) en sluit bij genoeg vaart of afstand. Niet
    /// bij opstelschermen: daar sleep je in de tekst.
    var pullsDown = false
    let close: () -> Void
    let closed: () -> Void
    @ViewBuilder var content: () -> Content
    @State private var up = false
    @State private var pull: CGFloat = 0
    @State private var atTop = true

    /// Glas: de kaart groeit uit de knop waarop getikt is (als de popover van liquidglass.onemorethink.dev, maar
    /// vlotter): 0 → 1, met een veer die iets voorbij schiet; de hoeken komen als laatste.
    @State private var grow = 0.0
    @State private var corners = 0.0
    /// De inhoud: komt op als het vlak er bijna is, en is bij sluiten als eerste weg.
    @State private var shown = 0.0
    @State private var origin: CGPoint?
    @State private var card: CGRect = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let glas = Ph.isGlas

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Ph.shade.opacity(glas ? 0.35 * min(grow, 1) : (up ? 0.35 : 0)).ignoresSafeArea()
                if glas {
                    // De kaart is zo hoog als zijn inhoud en ligt onderaan, bij de duim; hij groeit uit de knop.
                    VStack(spacing: 0) {
                        Spacer(minLength: 8)
                        card(tall: false)
                            .onPreferenceChange(PhSheetAtTopKey.self) { atTop = $0 }
                            .scrollDisabled(pull > 0)
                            .offset(y: pull)
                            // Ook de lege stukken van de kaart (tussen kop en knoppen) pakken het vegen.
                            .contentShape(Rectangle())
                            .simultaneousGesture(pullsDown ? pullGesture : nil)
                            .modifier(PhGrowStyle(glas: true, grow: grow, corners: corners, shown: shown,
                                                  origin: localOrigin, size: card.size))
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                                card = $0
                                PhSendFlight.card = $0
                            }
                            .onDisappear { PhSendFlight.card = .zero }
                        // Onder het toetsenbord loopt het blad door (anders schemert het donkere scherm erachter
                        // door de toetsen), tot en met de rand van de thuisbalk.
                        Ph.sheet.ignoresSafeArea(edges: .bottom).frame(height: 0).opacity(shown)
                    }
                    // Alleen de rand onderaan: het toetsenbord duwt de inhoud nog wel omhoog.
                    .ignoresSafeArea(.container, edges: .bottom)
                } else {
                    card(tall: true)
                        .padding(.top, 8)
                        .ignoresSafeArea(.container, edges: .bottom)
                        .modifier(PhFlipStyle(glas: false, up: up, size: proxy.size))
                }
            }
        }
        .onAppear {
            if glas {
                origin = PhTouchProbe.lastTouch
                if reduceMotion { grow = 1; corners = 1; shown = 1; return }
                withAnimation(PhMotion.open) { grow = 1 }
                // De hoeken blijven rond tot het vlak ruim halverwege is; de inhoud komt op tussen 0,3 en 0,7 van de weg.
                withAnimation(.easeOut(duration: 0.16).delay(0.16)) { corners = 1 }
                withAnimation(.easeOut(duration: 0.2).delay(0.09)) { shown = 1 }
            } else {
                // Van achter naar voren met een klein naveren ("back", 0,34 s).
                withAnimation(.timingCurve(0.34, 1.4, 0.64, 1, duration: 0.34)) { up = true }
            }
        }
        .onChange(of: closing) { _, isClosing in
            guard isClosing else { return }
            if glas {
                // Verstuurd: de kaart is al als vlucht vertrokken (`PhSendFlight`).
                if reduceMotion || PhSendFlight.isFresh { closed(); return }
                // Rustiger dicht: de inhoud gaat eerst, de kaart krimpt terug in de knop en remt af.
                withAnimation(PhMotion.contentOut) { shown = 0 }
                withAnimation(PhMotion.close) {
                    grow = 0
                    corners = 0
                } completion: {
                    closed()
                }
            } else {
                withAnimation(.timingCurve(0.32, 0, 0.67, 0, duration: PhFold.duration)) {
                    up = false
                } completion: {
                    closed()
                }
            }
        }
    }

    private func card(tall: Bool) -> some View {
        content()
            // Glas: zo hoog als de inhoud (onderaan, bij de duim); anders het hele scherm.
            .environment(\.phInCover, true)
            .frame(maxWidth: .infinity, maxHeight: tall ? .infinity : nil)
            .background { if glas { Ph.sheet } else { PhPaper() } }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: glas ? PhSize.pane : 14,
                                              topTrailingRadius: glas ? PhSize.pane : 14, style: .continuous))
            .overlay(alignment: .top) { grabber }
    }

    /// Omlaag vegen waar je ook begint, als de inhoud bovenaan staat; het greepje hoeft niet.
    private var pullGesture: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { value in
                let down = value.translation.height
                guard atTop || pull > 0, down > 0, pull > 0 || down > abs(value.translation.width) else { return }
                pull = down
            }
            .onEnded { value in
                guard pull > 0 else { return }
                // Een lage kaart (bijna leeg) hoeft niet 90 pt omlaag: een derde van zijn hoogte is genoeg.
                if pull > min(90, card.height / 3) || value.predictedEndTranslation.height > 260 {
                    close()
                } else {
                    withAnimation(PhMotion.open) { pull = 0 }
                }
            }
    }

    /// De plek van de tik binnen de kaart; zonder tik midden onderaan.
    private var localOrigin: CGPoint {
        guard card.width > 0 else { return .zero }
        let point = origin ?? CGPoint(x: card.midX, y: card.maxY - 80)
        return CGPoint(x: point.x - card.minX, y: point.y - card.minY)
    }

    private var grabber: some View {
        Capsule()
            .fill(Ph.line)
            .frame(width: 38, height: 5)
            .padding(.top, 6)
            .frame(maxWidth: .infinity, minHeight: 22, alignment: .top)
            .contentShape(PhRect())
            .gesture(DragGesture(minimumDistance: 10).onEnded { value in
                if value.translation.height > 70 { close() }
            })
            .accessibilityHidden(true)
    }
}

/// De klap van achter naar voren (alle thema's behalve Glas).
private struct PhFlipStyle: ViewModifier {
    let glas: Bool
    let up: Bool
    let size: CGSize

    func body(content: Content) -> some View {
        if glas {
            content
        } else {
            // Perspectief als in het filmpje (1100 punten): SwiftUI rekent relatief tot de grootste maat.
            // 89, niet 90: plat op de kant krijgt glas in de kaart (de knop Sluit) een ongeldige maat en
            // crasht de app (CALayer setBounds, NaN).
            content.rotation3DEffect(.degrees(up ? 0 : 89), axis: (x: 1, y: 0, z: 0), anchor: .bottom,
                                     perspective: max(size.height, size.width, 1) / 1100)
        }
    }
}

/// Glas: de kaart als vlak dat uit de knop groeit. Het vlak begint als rondje van 56 punten om de tik; de inhoud ligt
/// er vanaf het begin in, groeit mee en komt pas op als het vlak er bijna is.
private struct PhGrowStyle: ViewModifier {
    let glas: Bool
    let grow: Double
    let corners: Double
    let shown: Double
    let origin: CGPoint
    let size: CGSize

    /// De kant van de knop: van daaruit komt de inhoud iets groter binnen (MENU.contentZoom).
    private var anchor: UnitPoint {
        guard size.width > 0, size.height > 0 else { return .bottom }
        return UnitPoint(x: min(max(origin.x / size.width, 0), 1), y: min(max(origin.y / size.height, 0), 1))
    }

    func body(content: Content) -> some View {
        if glas {
            content
                .opacity(shown)
                .scaleEffect(1 + 0.06 * (1 - min(grow, 1)), anchor: anchor)
                .background { PhGrowShape(origin: origin, grow: grow, corners: corners).fill(Ph.sheet) }
                .mask { PhGrowShape(origin: origin, grow: grow, corners: corners) }
                .shadow(color: Ph.shade.opacity(0.18 * min(grow, 1)), radius: 24, y: 8)
                // Het laatste stuk vervaagt het vlak: anders blijft er bij sluiten een los bolletje over dat nog naar de
                // knop vliegt (en bij een open toetsenbord op de verkeerde plek begint).
                .opacity(min(1, max(0, grow) * 2.5))
        } else {
            content
        }
    }
}

/// Een afgeronde rechthoek die van een rondje om `origin` naar de hele kaart groeit (en iets voorbij bij `grow` > 1).
private struct PhGrowShape: Shape {
    let origin: CGPoint
    var grow: Double
    var corners: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(grow, corners) }
        set { grow = newValue.first; corners = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let start = CGRect(x: origin.x - 28, y: origin.y - 28, width: 56, height: 56)
        let t = CGFloat(grow)
        let frame = CGRect(x: start.minX + (rect.minX - start.minX) * t,
                           y: start.minY + (rect.minY - start.minY) * t,
                           width: max(start.width + (rect.width - start.width) * t, 0),
                           height: max(start.height + (rect.height - start.height) * t, 0))
        let radius = 28 + (PhSize.pane - 28) * CGFloat(min(max(corners, 0), 1))
        return Path(roundedRect: frame, cornerRadius: min(radius, frame.height / 2, frame.width / 2),
                    style: .continuous)
    }
}

/// Toont een opstelscherm met de klap (`PhFlipIn`) in plaats van als blad. Sluiten (de knop in het scherm, `dismiss`
/// of het item op nil) klapt het weer naar achter.
private struct PhFlipCover<Item: Identifiable, CoverContent: View>: ViewModifier {
    @Binding var item: Item?
    var onDismiss: (() -> Void)?
    var pullsDown = false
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
                PhFlipIn(closing: closing, pullsDown: pullsDown, close: close, closed: finish) {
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
    /// Een blad bij iets dat je aantikt (een taak, een tijdregel). Glas: het groeit uit waar je tikte en krimpt daar
    /// weer in, zoals een opstelscherm; anders het blad van iOS.
    @ViewBuilder func phPanel<Item: Identifiable, C: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                                           @ViewBuilder content: @escaping (Item) -> C) -> some View {
        if Ph.isGlas {
            modifier(PhFlipCover(item: item, onDismiss: onDismiss, pullsDown: true, cover: content))
        } else {
            sheet(item: item, onDismiss: onDismiss, content: content)
        }
    }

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
