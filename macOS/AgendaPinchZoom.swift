import AppKit
import SwiftUI

/// Knijpen op het trackpad en ⌘ met het scrollwiel zoomen in de uren van de agenda (meer of minder uren in beeld). Het
/// tijdstip onder de muis blijft onder de muis staan. Hoort als achtergrond op het raster in de ScrollView: zo kent hij
/// het scrollvenster dat hij moet bijschuiven.
struct AgendaPinchZoom: NSViewRepresentable {
    /// De muis staat boven de agenda (niet onder de tijdlijn, het adresboek of de mail die eroverheen ligt).
    let active: () -> Bool
    /// Zoom met deze factor; geeft de verhouding nieuw/oud terug, of nil als er niets verandert (al helemaal in of uit).
    let onZoom: (CGFloat) -> CGFloat?

    func makeNSView(context: Context) -> ZoomView {
        let view = ZoomView()
        view.active = active
        view.onZoom = onZoom
        return view
    }

    func updateNSView(_ view: ZoomView, context: Context) {
        view.active = active
        view.onZoom = onZoom
    }

    static func dismantleNSView(_ view: ZoomView, coordinator: ()) { view.stop() }

    /// Testmodus: `-agendaZoomTest 2` zoomt na vijf seconden met deze factor rond het midden (geposte gebaren komen in
    /// een testkopie niet aan).
    static let testNotification = Notification.Name("AgendaPinchZoomTest")

    final class ZoomView: NSView {
        var active: (() -> Bool)?
        var onZoom: ((CGFloat) -> CGFloat?)?
        private var monitor: Any?
        private var frameObserver: NSObjectProtocol?
        private var testObserver: NSObjectProtocol?
        /// Wat bij de volgende opmaak (de nieuwe hoogte van het raster) bovenaan moet staan.
        private var pending: Pending?

        private struct Pending {
            /// Bovenkant van het raster in het document, en het punt onder de muis in het raster (vóór het zoomen).
            var gridTop: CGFloat
            var gridY: CGFloat
            /// Afstand van de muis tot de bovenkant van wat in beeld is.
            var fromTop: CGFloat
            var ratio: CGFloat
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.magnify, .scrollWheel]) { [weak self] event in
                guard let self else { return event }
                return MainActor.assumeIsolated { self.handle(event) } ? nil : event
            }
            if TestMode.isOn {
                testObserver = NotificationCenter.default.addObserver(forName: AgendaPinchZoom.testNotification,
                                                                      object: nil, queue: .main) { [weak self] note in
                    MainActor.assumeIsolated {
                        guard let self, let factor = note.object as? CGFloat,
                              let clip = self.enclosingScrollView?.contentView else { return }
                        let middle = NSPoint(x: clip.bounds.midX, y: clip.bounds.midY)
                        self.zoom(by: factor, at: clip.convert(middle, to: nil))
                    }
                }
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            if let frameObserver { NotificationCenter.default.removeObserver(frameObserver) }
            frameObserver = nil
            if let testObserver { NotificationCenter.default.removeObserver(testObserver) }
            testObserver = nil
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }

        private func handle(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, active?() == true,
                  let clip = enclosingScrollView?.contentView,
                  clip.bounds.contains(clip.convert(event.locationInWindow, from: nil)) else { return false }
            let factor: CGFloat
            if event.type == .magnify {
                // Eén keer helemaal knijpen is ongeveer ×2: van de hele werkdag naar een paar uur.
                factor = exp(event.magnification * 1.4)
            } else {
                guard event.modifierFlags.contains(.command) else { return false }
                // Wiel van je af (ook met natuurlijk scrollen) is inzoomen; één tik is ongeveer ×1,15.
                let away = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY
                factor = exp(away * (event.hasPreciseScrollingDeltas ? 0.006 : 0.14))
            }
            zoom(by: factor, at: event.locationInWindow)
            return true
        }

        private func zoom(by factor: CGFloat, at point: NSPoint) {
            guard let scroll = enclosingScrollView, let document = scroll.documentView,
                  let ratio = onZoom?(factor) else { return }
            if pending == nil {
                // Alles van boven gemeten, of de weergaven nu omgekeerd zijn of niet.
                let clip = scroll.contentView
                let local = convert(point, from: nil)
                let inClip = clip.convert(point, from: nil)
                let top = convert(NSPoint(x: 0, y: isFlipped ? 0 : bounds.height), to: document).y
                pending = Pending(gridTop: document.isFlipped ? top : document.frame.height - top,
                                  gridY: isFlipped ? local.y : bounds.height - local.y,
                                  fromTop: clip.isFlipped ? inClip.y - clip.bounds.minY : clip.bounds.maxY - inClip.y,
                                  ratio: 1)
                watch(document)
            }
            pending?.ratio *= ratio
            // Mocht de hoogte niet veranderen (of de melding uitblijven): straks toch.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.apply() }
        }

        private func watch(_ document: NSView) {
            guard frameObserver == nil else { return }
            document.postsFrameChangedNotifications = true
            frameObserver = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification,
                                                                   object: document, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.apply() }
            }
        }

        /// Het raster is opnieuw opgemaakt: schuif zo dat het tijdstip onder de muis weer onder de muis staat.
        private func apply() {
            guard let pending, let scroll = enclosingScrollView, let document = scroll.documentView else { return }
            self.pending = nil
            let clip = scroll.contentView
            let height = document.frame.height, visible = clip.bounds.height
            let top = min(max(0, pending.gridTop + pending.gridY * pending.ratio - pending.fromTop), max(0, height - visible))
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: clip.isFlipped ? top : height - top - visible))
            scroll.reflectScrolledClipView(clip)
        }
    }
}
