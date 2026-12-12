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
/// foto wordt donkerder (0 → 0,55).
private struct PhFoldingImage: View {
    let fold: PhFoldState.Fold
    @State private var progress = 0.0

    var body: some View {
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

/// Legt het venster van de app vast voor `PhFold` (de foto wordt van precies dit venster gemaakt).
struct PhWindowReader: UIViewRepresentable {
    final class Probe: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window {
                PhFold.window = window
                PhThemeStore.shared.followSystem()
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
                    // Alleen de rand onderaan: het toetsenbord duwt de inhoud nog wel omhoog.
                    .ignoresSafeArea(.container, edges: .bottom)
                    // Perspectief als in het filmpje (1100 punten): SwiftUI rekent relatief tot de grootste maat.
                    // 89, niet 90: plat op de kant krijgt glas in de kaart (de knop Sluit) een ongeldige maat en
                    // crasht de app (CALayer setBounds, NaN).
                    .rotation3DEffect(.degrees(up ? 0 : 89), axis: (x: 1, y: 0, z: 0), anchor: .bottom,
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
