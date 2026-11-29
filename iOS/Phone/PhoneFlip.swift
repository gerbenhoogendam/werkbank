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
        clip.layer.anchorPoint = CGPoint(x: 0.5, y: 1)
        clip.layer.position = CGPoint(x: window.bounds.midX, y: height)
        var start = CATransform3DIdentity
        start.m34 = -1 / 1100
        clip.layer.transform = start
        window.addSubview(clip)
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseIn]) {
            var end = CATransform3DIdentity
            end.m34 = -1 / 1100
            end = CATransform3DRotate(end, 88 * .pi / 180, 1, 0, 0)
            end = CATransform3DTranslate(end, 0, 0, -40)
            clip.layer.transform = end
            shade.alpha = 0.55
        } completion: { _ in
            clip.removeFromSuperview()
        }
    }
}

/// Het opstelscherm als kaart die van achter naar voren klapt, met het scherm erachter licht gedimd. Omlaag trekken aan
/// het greepje bovenaan sluit (net als bij een blad).
struct PhFlipIn<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(\.dismiss) private var dismiss
    @State private var up = false

    var body: some View {
        ZStack(alignment: .top) {
            Ph.shade.opacity(up ? 0.35 : 0).ignoresSafeArea()
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(PhPaper())
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14))
                .overlay(alignment: .top) { grabber }
                .padding(.top, 8)
                .ignoresSafeArea(edges: .bottom)
                .rotation3DEffect(.degrees(up ? 0 : 90), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.45)
                .opacity(up ? 1 : 0)
        }
        .onAppear {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.72)) { up = true }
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
                if value.translation.height > 70 { dismiss() }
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

    func body(content: Content) -> some View {
        content
            .onChange(of: item?.id) { _, _ in sync() }
            .onAppear { sync() }
            .fullScreenCover(item: Binding(get: { shown }, set: { value in
                if value == nil { close() }
            }), onDismiss: onDismiss) { value in
                PhFlipIn { cover(value) }
                    .presentationBackground(.clear)
            }
    }

    private func sync() {
        if let item {
            guard shown?.id != item.id else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { shown = item }
        } else if shown != nil {
            close()
        }
    }

    private func close() {
        guard shown != nil else { return }
        PhFold.foldAway()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { shown = nil }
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
