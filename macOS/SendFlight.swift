import AppKit
import SwiftUI

/// Onthoudt het vlak dat na versturen of bewaren vertrekt (`FlightProbe` als achtergrond van dat vlak).
final class FlightSource {
    weak var view: NSView?
}

struct FlightProbe: NSViewRepresentable {
    let source: FlightSource

    func makeNSView(context: Context) -> NSView {
        let view = ProbeView()
        source.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        source.view = view
    }

    private final class ProbeView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// Glas: een verstuurde mail of nieuwe afspraak vliegt als afbeelding de diepte in tot een punt iets boven het midden
/// van het hoofdvenster; daar loopt één drukgolf door de inhoud (`Verzendvlucht`). In een doorzichtig venster dat geen
/// invoer onderschept; elke vlucht heeft zijn eigen venster en ruimt alleen dat op.
@MainActor
enum SendFlight {
    private static var startedAt: CFTimeInterval = -10
    private static var overlays: [NSWindow] = []

    /// Er is net een vlucht begonnen: wat nu sluit (paneel, los venster), doet dat zonder eigen animatie.
    static var isFresh: Bool { CACurrentMediaTime() - startedAt < 0.3 }

    /// Leg het vlak vast vóór het verdwijnt. `false`: geen vlucht (ander thema, geen hoofdvenster, geen afbeelding);
    /// het sluit dan zoals altijd.
    @discardableResult
    static func start(from view: NSView?, cornerRadius: CGFloat) -> Bool {
        guard ThemeStore.shared.look == .glas, let view, let source = view.window, source.isVisible,
              let main = DuoWindowFold.shared.mainWindow, main.isVisible, !main.isMiniaturized else { return false }
        // Het zichtbare deel (een antwoord kan half uit beeld gescrold zijn), in schermcoördinaten.
        let rect = source.convertToScreen(view.convert(view.visibleRect, to: nil)).integral
        guard rect.width > 1, rect.height > 1,
              let piece = DuoWindowFold.image(of: source, screenRect: rect) else { return false }

        let mainFrame = main.frame
        // Ruimte om het vlak: gekanteld is de onderrand ruim een vijfde breder.
        let frame = mainFrame.union(rect).insetBy(dx: -200, dy: -200)
        // Van schermcoördinaten (y omhoog) naar de laag (oorsprong linksboven).
        func local(_ r: CGRect) -> CGRect {
            CGRect(x: r.minX - frame.minX, y: frame.maxY - r.maxY, width: r.width, height: r.height)
        }
        let target = Verzendvlucht.doel(in: mainFrame.size)
        let centre = CGPoint(x: (mainFrame.minX + target.centrum.x).rounded(),
                             y: (mainFrame.maxY - target.centrum.y).rounded())
        let reach = (target.straal + 16).rounded(.up)
        let patch = CGRect(x: centre.x - reach, y: centre.y - reach, width: reach * 2, height: reach * 2)

        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let images = Verzendbeelden(stuk: piece)
        let start = CACurrentMediaTime()
        startedAt = start

        let overlay = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.hasShadow = false
        overlay.ignoresMouseEvents = true
        overlay.isReleasedWhenClosed = false
        overlay.animationBehavior = .none
        overlay.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        overlay.contentView = NSHostingView(rootView: Verzendvlucht(
            beelden: images, paneel: local(rect), plek: local(patch),
            centrum: CGPoint(x: centre.x - frame.minX, y: frame.maxY - centre.y), straal: target.straal,
            hoekstraal: cornerRadius, start: start, rustig: calm))
        overlay.orderFrontRegardless()
        overlay.displayIfNeeded()
        overlays.append(overlay)

        Task { @MainActor in
            if calm {
                try? await Task.sleep(for: .seconds(Verzendvlucht.rustigeDuur + 0.03))
            } else {
                try? await Task.sleep(for: .seconds(Verzendpad.inslag - 0.07))
                // De golf vervormt een afbeelding van wat er nu ligt; die wordt bijgehouden zolang de golf loopt.
                // Verschuift of verandert het venster, dan stopt het effect meteen.
                while CACurrentMediaTime() - start < Verzendpad.duur, main.isVisible, main.frame == mainFrame {
                    images.plek = DuoWindowFold.image(of: main, screenRect: patch)
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            overlay.orderOut(nil)
            overlays.removeAll { $0 === overlay }
        }
        return true
    }
}
