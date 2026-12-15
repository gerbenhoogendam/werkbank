import AppKit
import OSLog
import QuartzCore

/// Meet haperingen van de hoofddraad (doet niets zonder het argument): start met `-frameMeter <bestand>`. Elke seconde komt er een regel bij met het
/// aantal beelden, het langste beeld (ms) en hoeveel beelden langer dan 1/60 s duurden; elk traag beeld en elke klik,
/// toets of schuifbeweging krijgt een eigen regel, zodat te zien is wat de hapering gaf. Met `-frameMeter log` (of
/// als het bestand niet gemaakt kan worden: de gewone app zit in de zandbak) gaan alleen de trage beelden en de
/// kliks naar het systeemlogboek: `/usr/bin/log show --last 10m --predicate 'subsystem == "werkbank.beeldmeter"'`.
/// Toetsen komen daar niet in.
@MainActor
final class FrameMeter: NSObject {
    static let shared = FrameMeter()

    private var link: CADisplayLink?
    private var handle: FileHandle?
    private let log = Logger(subsystem: "werkbank.beeldmeter", category: "beelden")
    private var last: CFTimeInterval = 0
    private var second = 0
    private var frames = 0
    private var slow = 0
    private var worst = 0.0
    private let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    func startIfAsked() {
        guard link == nil, let path = UserDefaults.standard.string(forKey: "frameMeter"),
              let screen = NSScreen.main else { return }
        if path != "log", FileManager.default.createFile(atPath: path, contents: nil) {
            handle = FileHandle(forWritingAtPath: path)
        } else {
            log.notice("beeldmeter aan")
        }
        let link = screen.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .keyDown, .scrollWheel]) { [weak self] event in
            let place = event.type == .keyDown ? "toets \(event.keyCode)"
                : "\(Int(event.locationInWindow.x)),\(Int((event.window?.frame.height ?? 0) - event.locationInWindow.y))"
            let kind = [.leftMouseDown: "neer", .leftMouseUp: "op", .scrollWheel: "schuif"][event.type] ?? ""
            self?.write("\(kind) \(place)")
            return event
        }
        if TestMode.isOn, UserDefaults.standard.bool(forKey: "frameMeterRonde") { Task { await round() } }
    }

    /// Testmodus, `-frameMeterRonde YES`: de app doet zelf een vaste ronde, zodat de meting niet afhangt van een
    /// testtool (die zelf haperingen geeft). Elke handeling staat als "ronde …" in het bestand, daarna "ronde klaar".
    /// Meten kan alleen met het scherm aan en ontgrendeld: anders tekent macOS niets en staat er geen enkel beeld.
    private func round() async {
        try? await Task.sleep(for: .seconds(9))
        let day = Calendar.current.startOfDay(for: Date())
        let events = CalendarService.shared.events(from: day.addingTimeInterval(-7 * 86400),
                                                   to: day.addingTimeInterval(7 * 86400), hiddenCalendarIDs: [])
        if let event = events.first(where: { !($0.location ?? "").isEmpty }) ?? events.first {
            for _ in 0..<5 {
                write("ronde afspraak openen")
                EventDetailStore.shared.present(.existing(event), day: Calendar.current.startOfDay(for: event.start))
                try? await Task.sleep(for: .milliseconds(1500))
                write("ronde afspraak sluiten")
                EventDetailStore.shared.close()
                try? await Task.sleep(for: .milliseconds(1000))
            }
        }
        for _ in 0..<6 {
            write("ronde agenda vergroten of verkleinen")
            EventDetailStore.shared.enlarged.toggle()
            try? await Task.sleep(for: .milliseconds(1200))
        }
        write("ronde klaar")
    }

    private func write(_ text: String) {
        if let handle {
            handle.write(Data("\(clock.string(from: .now)) \(text)\n".utf8))
        } else if !text.contains("toets"), !text.hasSuffix("traag=0") {
            log.notice("\(text, privacy: .public)")
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        defer { last = now }
        guard last > 0 else { return }
        let gap = (now - last) * 1000
        if Int(now) != second {
            if frames > 0 {
                write("beelden=\(frames) langste=\(Int(worst.rounded())) traag=\(slow)")
            }
            second = Int(now)
            frames = 0
            slow = 0
            worst = 0
        }
        frames += 1
        worst = max(worst, gap)
        // 1/60 s is 16,7 ms; een halve milliseconde speling voor de klok.
        if gap > 17.2 {
            slow += 1
            write("TRAAG \(Int(gap.rounded())) ms")
        }
    }
}
