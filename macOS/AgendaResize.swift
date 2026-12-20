import AppKit
import QuartzCore
import SwiftUI

/// Agenda groot of klein (de knop in de agendakop). Een effen paneel in de kleur van de agenda groeit of krimpt naar de
/// nieuwe maat, in een eigen laag van Core Animation boven het venster: die beweegt ook door als de hoofddraad bezig
/// is. Daarop staat de afbeelding van de agenda zoals hij was, op ware grootte linksboven (niet uitgerekt), en die
/// vervaagt onderweg. Ondertussen staat de echte agenda in één keer op zijn nieuwe maat en wordt hij, bijna
/// onzichtbaar, opnieuw opgebouwd; daarna vloeit het paneel over in de echte agenda. Zelf meegroeien rekende bij elk
/// beeld de hele agenda opnieuw door (45–130 ms per beeld, 18 dec); de afbeelding uitrekken gaf wazige, opgeblazen of
/// platgedrukte letters en twee agenda's door elkaar (20 dec).
@MainActor @Observable final class AgendaResize {
    static let shared = AgendaResize()

    /// Tijdens de beweging: de echte agenda bijna onzichtbaar. Niet helemaal: dan slaat SwiftUI het tekenen over, en dat
    /// kwam dan pas bij het overvloeien.
    private(set) var flying = false

    /// Gemeten door `MainView`, in vensterpunten (y omlaag): het agendavlak nu, het vlak waarover hij groeit, en zijn
    /// gewone maat (linksonder in dat vlak).
    @ObservationIgnored var panel: CGRect = .zero
    @ObservationIgnored var area: CGRect = .zero
    @ObservationIgnored var smallSize: CGSize = .zero

    /// Als `.spring(response: 0.24, dampingFraction: 0.8)`, zoals het groeien eerder in SwiftUI ging.
    private static let stiffness: CGFloat = 685
    private static let damping: CGFloat = 41.9
    private static let fade = 0.15

    func toggle() {
        let store = EventDetailStore.shared
        guard !flying else { return }
        let to = store.enlarged
            ? CGRect(x: area.minX, y: area.maxY - smallSize.height, width: smallSize.width, height: smallSize.height)
            : area
        guard let window = DuoWindowFold.shared.mainWindow, window.isVisible, !window.isMiniaturized,
              window.occlusionState.contains(.visible), let view = window.contentView,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              panel.width > 1, to.width > 1, to.height > 1,
              let image = DuoWindowFold.image(of: window, screenRect: Self.screenRect(panel, in: view))
        else {
            store.enlarged.toggle()
            return
        }

        let overlay = NSWindow(contentRect: window.frame, styleMask: .borderless, backing: .buffered, defer: false)
        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.hasShadow = false
        overlay.ignoresMouseEvents = true
        overlay.isReleasedWhenClosed = false
        overlay.animationBehavior = .none
        let host = NSView(frame: NSRect(origin: .zero, size: window.frame.size))
        host.wantsLayer = true
        overlay.contentView = host

        let from = overlay.convertFromScreen(Self.screenRect(panel, in: view))
        let end = overlay.convertFromScreen(Self.screenRect(to, in: view))
        // Het paneel: de kleur van de rand van de agenda (in Glas de marge van 10 rond de inhoud).
        let panelLayer = CALayer()
        panelLayer.backgroundColor = Self.edgeColor(of: image, scale: window.backingScaleFactor)
        // De agenda zoals hij was: op ware grootte, vast aan de linkerbovenhoek, afgeknipt op het paneel.
        let content = CALayer()
        content.contents = image
        content.contentsGravity = .topLeft
        content.contentsScale = window.backingScaleFactor
        let layers = [panelLayer, content]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in layers {
            layer.cornerRadius = ThemeStore.shared.look.panelRadius
            layer.cornerCurve = .continuous
            layer.masksToBounds = true
            layer.anchorPoint = .zero
            layer.position = from.origin
            layer.bounds = CGRect(origin: .zero, size: from.size)
            host.layer?.addSublayer(layer)
        }
        CATransaction.commit()
        window.addChildWindow(overlay, ordered: .above)
        CATransaction.flush()
        // De afbeelding ligt nu precies over de agenda: die kan weg (een licht beeld).
        flying = true

        Task { @MainActor in
            // Pas als de agenda onzichtbaar is: bewegen, en de nieuwe maat (een zwaar beeld, dat nu niet te zien is).
            try? await Task.sleep(for: .milliseconds(25))
            var settle = 0.0
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for layer in layers {
                layer.position = end.origin
                layer.bounds = CGRect(origin: .zero, size: end.size)
                for (key, start, stop) in [("position", NSValue(point: from.origin), NSValue(point: end.origin)),
                                           ("bounds.size", NSValue(size: from.size), NSValue(size: end.size))] {
                    let spring = CASpringAnimation(keyPath: key)
                    spring.mass = 1
                    spring.stiffness = Self.stiffness
                    spring.damping = Self.damping
                    spring.fromValue = start
                    spring.toValue = stop
                    spring.duration = spring.settlingDuration
                    settle = max(settle, spring.duration)
                    layer.add(spring, forKey: key)
                }
            }
            // De oude agenda vervaagt in de eerste helft van de beweging: daarna groeit alleen het paneel.
            content.opacity = 0
            let vanish = CABasicAnimation(keyPath: "opacity")
            vanish.fromValue = 1
            vanish.toValue = 0
            vanish.duration = settle * 0.45
            vanish.timingFunction = CAMediaTimingFunction(name: .easeOut)
            content.add(vanish, forKey: "fade")
            CATransaction.commit()
            CATransaction.flush()
            store.enlarged.toggle()

            try? await Task.sleep(for: .seconds(settle))
            flying = false
            // Een paar beelden voor de echte agenda op volle sterkte, dan pas de afbeelding weg.
            try? await Task.sleep(for: .milliseconds(50))
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            panelLayer.opacity = 0
            CATransaction.commit()
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = Self.fade
            panelLayer.add(fade, forKey: "fade")
            try? await Task.sleep(for: .seconds(Self.fade + 0.05))
            window.removeChildWindow(overlay)
            overlay.orderOut(nil)
        }
    }

    /// De kleur van de afbeelding op 5 punten van de linkerrand, halverwege: de achtergrond van het paneel.
    private static func edgeColor(of image: CGImage, scale: CGFloat) -> CGColor {
        var pixel = [UInt8](repeating: 0, count: 4)
        let x = min(image.width - 1, Int(5 * scale)), y = image.height / 2
        guard let dot = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return NSColor(ThingsColor.agendaBackground).cgColor }
        context.draw(dot, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return CGColor(srgbRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
    }

    /// Een rechthoek in SwiftUI-vensterpunten (y omlaag, vanaf de inhoud van het venster) in schermcoördinaten.
    private static func screenRect(_ rect: CGRect, in view: NSView) -> CGRect {
        let local = view.isFlipped ? rect : CGRect(x: rect.minX, y: view.bounds.height - rect.maxY,
                                                   width: rect.width, height: rect.height)
        guard let window = view.window else { return .zero }
        return window.convertToScreen(view.convert(local, to: nil))
    }
}
