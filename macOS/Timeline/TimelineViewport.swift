import AppKit
import SwiftUI

/// Wat er van de dag in beeld is. Traploos zoomen rond de muis: knijpen op het trackpad, of ⌘ en scrollen met de muis.
/// Scrollen zonder ⌘ schuift door de dag. De knoppen springen naar de werkdag (8 tot 18 uur, als de dag langer is),
/// 3 uur, 1 uur, 15 min en 5 min.
@MainActor
@Observable
final class TimelineViewport {
    /// Lengte van wat in beeld is; nil is de hele dag.
    var span: TimeInterval?
    var center = Date.now
    /// Het gekozen tijdstip (de oranje lijn).
    var playhead = Date.now
    var day: ClosedRange<Date> = Date.now...Date.now.addingTimeInterval(3600)
    /// De werkdag van die dag (8 tot 18 uur): valt altijd binnen `day`.
    var workday: ClosedRange<Date> = Date.now...Date.now.addingTimeInterval(3600)
    /// Waar de muis over de banen staat (0…1 langs de tijd); nil als hij er niet staat.
    @ObservationIgnored var hover: CGFloat?
    /// Lengte van de banen in punten (voor schuiven met het scrollwiel).
    @ObservationIgnored var length: CGFloat = 1
    @ObservationIgnored var vertical = false
    /// De banen staan in een lijst die op en neer scrolt (Appgebruik open).
    @ObservationIgnored var listScrolls = false
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var flight: Task<Void, Never>?
    /// De open tijdlijn, voor de beeldmeter (`-frameMeterAlleen tijdlijn`).
    static weak var active: TimelineViewport?

    /// Tot op de minuut: kleiner dan vijf minuten in beeld heeft geen zin.
    static let minimum: TimeInterval = 5 * 60
    static let presets: [TimeInterval] = [3 * 3600, 3600, 15 * 60, 5 * 60]

    private var dayLength: TimeInterval { day.upperBound.timeIntervalSince(day.lowerBound) }

    var visible: ClosedRange<Date> {
        let length = min(span ?? dayLength, dayLength)
        let start = min(max(center.addingTimeInterval(-length / 2), day.lowerBound), day.upperBound.addingTimeInterval(-length))
        return start...start.addingTimeInterval(length)
    }

    private var visibleLength: TimeInterval { visible.upperBound.timeIntervalSince(visible.lowerBound) }
    private var workLength: TimeInterval { workday.upperBound.timeIntervalSince(workday.lowerBound) }

    /// Er ligt iets vast buiten de werkdag: dan is de werkdag een eigen stand, tussen de hele dag en 3 uur.
    var hasWorkday: Bool { dayLength > workLength + 1 }
    /// Precies de werkdag in beeld.
    var showsWorkday: Bool {
        abs(visible.lowerBound.timeIntervalSince(workday.lowerBound)) < 1 && abs(visibleLength - workLength) < 1
    }

    /// De werkdag in beeld, van 8 tot 18 uur.
    func showWorkday() {
        flight?.cancel()
        span = hasWorkday ? workLength : nil
        center = workday.lowerBound.addingTimeInterval(workLength / 2)
    }

    var canZoomIn: Bool { visibleLength > Self.minimum + 1 }
    var canZoomOut: Bool { span != nil }

    var name: String {
        if showsWorkday { return "Werkdag" }
        guard span != nil else { return "Dag" }
        let minutes = Int((visibleLength / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        let hours = (visibleLength / 1800).rounded() / 2
        return (hours == hours.rounded() ? "\(Int(hours))" : String(format: "%.1f", hours).replacingOccurrences(of: ".", with: ","))
            + " uur"
    }

    /// Streepjes per minuut, 5, 15 minuten of uur: hooguit veertien in beeld.
    var tickStep: TimeInterval {
        let length = visibleLength
        return [60, 120, 300, 600, 900, 1800, 3600, 7200].first { length / $0 <= 14 } ?? 7200
    }

    /// `factor` > 1 zoomt in. De tijd op `fraction` (onder de muis) blijft op zijn plek.
    func zoom(by factor: Double, at fraction: CGFloat?) {
        flight?.cancel()
        let range = visible
        let old = visibleLength
        let place = Double(min(max(fraction ?? 0.5, 0), 1))
        let anchor = range.lowerBound.addingTimeInterval(old * place)
        let new = min(max(old / factor, Self.minimum), dayLength)
        span = new >= dayLength - 1 ? nil : new
        center = anchor.addingTimeInterval(new * (0.5 - place))
    }

    /// De knoppen: naar de volgende vaste stand, rond `time`.
    func step(zoomIn: Bool, around time: Date) {
        flight?.cancel()
        let current = visibleLength
        // Tussen de hele dag en 3 uur ligt de werkdag.
        if hasWorkday, zoomIn ? current > workLength + 1 : current < workLength - 1 && current > Self.presets[0] - 1 {
            showWorkday()
            return
        }
        span = zoomIn ? Self.presets.first { $0 < current - 1 } ?? Self.minimum
            : Self.presets.last { $0 > current + 1 }.flatMap { $0 < dayLength ? $0 : nil }
        center = time
    }

    /// Glijdt in een halve seconde naar `time` (de knop Naar nu); zoomen of scrollen onderweg breekt het af.
    func fly(to time: Date) {
        flight?.cancel()
        let from = visible.lowerBound.addingTimeInterval(visibleLength / 2)
        let distance = time.timeIntervalSince(from)
        flight = Task { [weak self] in
            let frames = 30
            for frame in 1...frames {
                let t = Double(frame) / Double(frames)
                let eased = t < 0.5 ? 4 * t * t * t : 1 - pow(2 - 2 * t, 3) / 2
                self?.center = from.addingTimeInterval(distance * eased)
                try? await Task.sleep(for: .milliseconds(16))
                if Task.isCancelled { return }
            }
        }
    }

    func pan(points: CGFloat) {
        flight?.cancel()
        let length = visibleLength
        center = visible.lowerBound.addingTimeInterval(length / 2 + Double(points / max(self.length, 1)) * length)
    }

    // MARK: Trackpad en muis

    func startMonitor() {
        guard monitor == nil else { return }
        Self.active = self
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify]) { [weak self] event in
            let used = MainActor.assumeIsolated { self?.handle(event) ?? false }
            return used ? nil : event
        }
    }

    func stopMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        hover = nil
    }

    /// Alleen als de muis boven de banen staat; anders gaat het scrollen gewoon door (de kaarten bovenaan).
    private func handle(_ event: NSEvent) -> Bool {
        guard let hover else { return false }
        if event.type == .magnify {
            // Eén keer helemaal knijpen is ongeveer ×7: van de dag naar de minuut in drie keer.
            zoom(by: exp(Double(event.magnification) * 2), at: hover)
            return true
        }
        // Een muiswiel geeft regels (grove stappen), een trackpad punten (fijne).
        let precise = event.hasPreciseScrollingDeltas
        if event.modifierFlags.contains(.command) {
            // Wiel van je af (ook met natuurlijk scrollen) is inzoomen; één tik is ongeveer ×1,2.
            let away = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY
            zoom(by: exp(Double(away) * (precise ? 0.008 : 0.2)), at: hover)
            return true
        }
        guard span != nil else { return false }
        let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        // Met de apps open: op het trackpad scrolt op en neer langs de banen, opzij door de dag.
        if listScrolls, !vertical, event.hasPreciseScrollingDeltas, abs(dy) > abs(dx) { return false }
        pan(points: -(vertical || abs(dy) > abs(dx) ? dy : dx) * (precise ? 1 : 12))
        return true
    }
}
