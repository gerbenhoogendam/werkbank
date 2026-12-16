import AppKit
import SwiftUI

/// Het NSView van de kaartlaag, om een stuk van het venster vast te leggen.
struct WaterProbe: NSViewRepresentable {
    let source: FlightSource
    func makeNSView(context: Context) -> NSView { let v = Probe(); source.view = v; return v }
    func updateNSView(_ view: NSView, context: Context) { source.view = view }
    private final class Probe: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    /// `rect` in de coördinaten van de laag (y omlaag) als afbeelding van het venster.
    @MainActor static func image(_ rect: CGRect, from view: NSView?) -> CGImage? {
        guard let view, let window = view.window else { return nil }
        let local = view.isFlipped ? rect
            : CGRect(x: rect.minX, y: view.bounds.height - rect.maxY, width: rect.width, height: rect.height)
        return DuoWindowFold.image(of: window, screenRect: window.convertToScreen(view.convert(local, to: nil)).integral)
    }
}
