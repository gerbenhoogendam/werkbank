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
        let reach = (target.straal + 26).rounded(.up)
        let patch = CGRect(x: centre.x - reach, y: centre.y - reach, width: reach * 2, height: reach * 2)

        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let images = Verzendbeelden(stuk: piece)
        let start = CACurrentMediaTime()
        startedAt = start

        let overlay = layer(frame)
        overlay.contentView = NSHostingView(rootView: Verzendvlucht(
            beelden: images, paneel: local(rect), plek: local(patch),
            centrum: CGPoint(x: centre.x - frame.minX, y: frame.maxY - centre.y), straal: target.straal,
            hoekstraal: cornerRadius, start: start, rustig: calm))
        overlay.orderFrontRegardless()
        overlay.displayIfNeeded()
        overlays.append(overlay)

        Task { @MainActor in
            if calm {
                MailSounds.play(MailSounds.sent)
                try? await Task.sleep(for: .seconds(Verzendvlucht.rustigeDuur + 0.03))
            } else {
                // Het geluid begint met het wegschieten; zijn plof valt op de inslag, waar de drukgolf begint.
                try? await Task.sleep(for: .seconds(Verzendpad.inslag - MailSounds.sentThump))
                MailSounds.play(MailSounds.sent)
                try? await Task.sleep(for: .seconds(MailSounds.sentThump - 0.07))
                // De golf vervormt een afbeelding van wat er nu ligt; die wordt bijgehouden zolang de golf loopt.
                // Verschuift of verandert het venster, dan stopt het effect meteen.
                while CACurrentMediaTime() - start < Verzendpad.duur, main.isVisible, main.frame == mainFrame {
                    images.plek = await DuoWindowFold.imageInBackground(of: main, screenRect: patch)
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            overlay.orderOut(nil)
            overlays.removeAll { $0 === overlay }
        }
        return true
    }

    /// Een doorzichtig venster zonder invoer over `frame` (schermcoördinaten).
    private static func layer(_ frame: CGRect) -> NSWindow {
        let overlay = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.hasShadow = false
        overlay.ignoresMouseEvents = true
        overlay.isReleasedWhenClosed = false
        overlay.animationBehavior = .none
        overlay.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        return overlay
    }

    /// Een nieuwe afspraak: de kaart van de editor landt op zijn plek in de agenda (`Afspraaklanding`). Leg hem vast
    /// vóór de editor sluit. `false`: geen landing; de editor sluit dan zoals altijd.
    @discardableResult
    static func land(from view: NSView?, title: String, start: Date, end: Date, color: Color,
                     cornerRadius: CGFloat) -> Bool {
        guard ThemeStore.shared.look == .glas, let view, let source = view.window, source.isVisible,
              let main = DuoWindowFold.shared.mainWindow, main.isVisible, !main.isMiniaturized,
              let content = main.contentView else { return false }
        EventLanding.shared.arrive(start)
        let rect = source.convertToScreen(view.convert(view.visibleRect, to: nil)).integral
        guard rect.width > 1, rect.height > 1,
              let piece = DuoWindowFold.image(of: source, screenRect: rect) else { return false }
        let frame = main.frame.union(rect).insetBy(dx: -60, dy: -60)
        func local(_ r: CGRect) -> CGRect {
            CGRect(x: r.minX - frame.minX, y: frame.maxY - r.maxY, width: r.width, height: r.height)
        }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let key = EventLanding.key(title: title, start: start)
        let target = Landingsdoel()
        let began = CACurrentMediaTime()
        startedAt = began
        if !calm { EventLanding.shared.track(key) }

        let overlay = layer(frame)
        overlay.contentView = NSHostingView(rootView: Afspraaklanding(
            stuk: piece, doel: target, paneel: local(rect), title: title, tijd: EventLanding.tijd(start, end),
            kleur: color, vlak: ThingsColor.backgroundContent, inkt: ThingsColor.textPrimary,
            hoekstraal: cornerRadius, font: { .werk(size: $0, weight: $1) }, start: began, rustig: calm))
        overlay.orderFrontRegardless()
        overlay.displayIfNeeded()
        overlays.append(overlay)

        Task { @MainActor in
            if !calm { try? await Task.sleep(for: .seconds(EventLanding.duur - MailSounds.addedThump)) }
            MailSounds.play(MailSounds.added)
        }
        Task { @MainActor in
            // Het blok staat er zodra de agenda de nieuwe afspraak getekend heeft, en schuift nog mee met de agenda.
            while !calm, CACurrentMediaTime() - began < EventLanding.duur {
                if let block = EventLanding.shared.target(key) {
                    // `.global` is het inhoudsvlak van het hoofdvenster, oorsprong linksboven.
                    let inContent = content.isFlipped ? block
                        : CGRect(x: block.minX, y: content.bounds.height - block.maxY, width: block.width,
                                 height: block.height)
                    target.rect = local(main.convertToScreen(content.convert(inContent, to: nil)))
                }
                try? await Task.sleep(for: .milliseconds(16))
            }
            let total = calm ? Verzendvlucht.rustigeDuur : EventLanding.duur
            try? await Task.sleep(for: .seconds(max(0, total + 0.03 - (CACurrentMediaTime() - began))))
            overlay.orderOut(nil)
            overlays.removeAll { $0 === overlay }
        }
        return true
    }
}
