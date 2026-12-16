import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Een mail die je aan zijn greepje sleept: een donkere pil zoals de timer-pil, met het onderwerp.
struct MailDragBubble: View {
    let subject: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "envelope.fill")
                .font(.werk(size: 13, weight: .semibold))
                .foregroundStyle(ThingsColor.accent)
            Text(subject.isEmpty ? "(geen onderwerp)" : subject)
                .font(.werk(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .frame(height: 40)
        .frame(maxWidth: 280)
        .fixedSize()
        .background(Capsule().fill(Color.black.opacity(0.82)).shadow(color: .black.opacity(0.35), radius: 8, x: 0, y: 3))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .padding(12)   // ruimte voor de schaduw
    }

    /// Als afbeelding (sleepbeeld, en de bubbel waar het losse venster uit groeit).
    @MainActor static func image(subject: String, scale: CGFloat) -> NSImage? {
        let renderer = ImageRenderer(content: MailDragBubble(subject: subject))
        renderer.scale = scale
        return renderer.nsImage
    }
}

/// Het greepje van een mail als AppKit-sleepbron. Alleen zo is het terugschieten van het sleepbeeld uit te zetten als je
/// het naast een doel loslaat: dan groeit de mail daar als los venster uit de bubbel (`DuoWindowFold.showBubble`), in
/// plaats van dat het beeld eerst de app in schiet.
struct MailGrabSource: NSViewRepresentable {
    let subject: String
    let payload: Data
    let onBegin: () -> Void

    func makeNSView(context: Context) -> GrabView {
        let view = GrabView()
        update(view)
        return view
    }

    func updateNSView(_ view: GrabView, context: Context) { update(view) }

    private func update(_ view: GrabView) {
        view.subject = subject
        view.payload = payload
        view.onBegin = onBegin
    }

    final class GrabView: NSView, NSDraggingSource {
        var subject = ""
        var payload = Data()
        var onBegin: () -> Void = {}
        private var dragging = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) { dragging = false }

        override func mouseDragged(with event: NSEvent) {
            guard !dragging else { return }
            dragging = true
            let item = NSPasteboardItem()
            item.setData(payload, forType: NSPasteboard.PasteboardType(UTType.gmailMessage.identifier))
            let dragItem = NSDraggingItem(pasteboardWriter: item)
            let point = convert(event.locationInWindow, from: nil)
            let image = MailDragBubble.image(subject: subject, scale: window?.backingScaleFactor ?? 2)
            let size = image?.size ?? CGSize(width: 200, height: 64)
            dragItem.setDraggingFrame(CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                                             width: size.width, height: size.height), contents: image)
            onBegin()
            beginDraggingSession(with: [dragItem], event: event, source: self)
        }

        func draggingSession(_ session: NSDraggingSession,
                             sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            // Andere apps nemen de mail niet aan; binnen de app wel (kolommen, agenda, Claude, mailboxen).
            context == .withinApplication ? [.copy, .move, .generic] : []
        }

        func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
            session.animatesToStartingPositionsOnCancelOrFail = false
        }

        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            dragging = false
        }
    }
}
