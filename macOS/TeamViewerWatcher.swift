import AppKit
import CoreGraphics
import WerkbankCore

/// Ziet een TeamViewer-sessie aan het venster dat TeamViewer ervoor opent (titel = naam van de computer op afstand).
/// Gaat dat venster dicht, dan opent de snelle invoer (⌥⌘T) op Tijd schrijven met de duur al ingevuld.
@MainActor
final class TeamViewerWatcher {
    static let shared = TeamViewerWatcher()

    /// Open sessievensters: vensternummer → (begin, naam).
    private var sessions: [Int: (start: Date, name: String)] = [:]
    private var task: Task<Void, Never>?

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                await self?.tick()
            }
        }
    }

    private func tick() async {
        // De vensterlijst van het hele systeem kost tientallen milliseconden: buiten de hoofddraad, anders hapert het
        // beeld elke drie seconden.
        let open = await Task.detached { Self.sessionWindows() }.value
        for (id, name) in open where sessions[id] == nil { sessions[id] = (.now, name) }
        for (id, session) in sessions where open[id] == nil {
            sessions[id] = nil
            let end = Date.now
            let minutes = max(1, Int(end.timeIntervalSince(session.start) / 60 + 0.5))
            // "TeamViewer Laptop Mila, 22m 13:00-13:22": duur en van-tot staan meteen in de regel.
            let duration = minutes < 60 ? "\(minutes)m" : "\(minutes / 60)u \(String(format: "%02d", minutes % 60))m"
            let span = "\(session.start.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))-"
                + end.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
            QuickEntryController.shared.show(dictation: DictatedTimeEntry(
                performed: "TeamViewer \(session.name), \(duration) \(span)", minutes: minutes))
        }
    }

    /// Vensters van TeamViewer met een eigen titel: de hoofd- en klembordvensters heten "TeamViewer…", de rest is naamloos.
    /// shortcut: vensternamen van andere apps zijn alleen leesbaar met toestemming voor schermopname (die de
    /// feedback-screenshots al vragen); zonder die toestemming ziet dit niets.
    private nonisolated static func sessionWindows() -> [Int: String] {
        sessionWindows(in: CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [])
    }

    /// Dezelfde vensters uit een vensterlijst die er al is (de tijdlijn vraagt de lijst zelf al op).
    nonisolated static func sessionWindows(in list: [[String: Any]]) -> [Int: String] {
        var result: [Int: String] = [:]
        for window in list {
            guard (window[kCGWindowOwnerName as String] as? String) == "TeamViewer",
                  (window[kCGWindowLayer as String] as? Int) == 0,
                  let name = window[kCGWindowName as String] as? String, !name.isEmpty, !name.hasPrefix("TeamViewer"),
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  ((bounds["Height"] as? Double) ?? 0) >= 200,
                  let number = window[kCGWindowNumber as String] as? Int else { continue }
            result[number] = name
        }
        return result
    }
}
