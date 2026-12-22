import AppKit
import OSLog
import QuartzCore
import SwiftData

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
        if UserDefaults.standard.bool(forKey: "frameMeterRonde") {
            // Eén ding tien keer (`-frameMeterAlleen`): in de testmodus hetzelfde als in de echte app.
            let one = ["agenda", "week", "mail"].contains(UserDefaults.standard.string(forKey: "frameMeterAlleen") ?? "")
            Task { TestMode.isOn && !one ? await round() : await lookRound() }
        }
    }

    /// De agenda een week verder (`object`: +1) of terug (-1), voor de kijkronde.
    static let weekStep = Notification.Name("werkbank.beeldmeter.week")

    /// De echte app, `-frameMeterRonde YES`: alleen kijken en wisselen, niets in de gegevens veranderen. Twee keer langs
    /// alle onderdelen (koud en warm), weken vooruit en terug, de agenda groot en klein, de maandagenda en het zoeken.
    private func lookRound() async {
        try? await Task.sleep(for: .seconds(12))
        // `-frameMeterAlleen agenda`: alleen tien keer de agenda groot en klein (om één ding nauwkeurig te meten).
        // `-frameMeterAlleen week`: vijf weken vooruit en vijf terug. `-frameMeterAlleen mail`: vijf keer naar mail en terug.
        let only = UserDefaults.standard.string(forKey: "frameMeterAlleen")
        if only == "agenda" || only == "week" || only == "mail" {
            for i in 0..<10 {
                if only == "agenda" {
                    write("ronde agenda vergroten of verkleinen")
                    AgendaResize.shared.toggle()
                } else if only == "mail" {
                    write("ronde \(i % 2 == 0 ? "naar mail" : "naar zwoegbank")")
                    WindowRouter.show(mail: i % 2 == 0)
                    try? await Task.sleep(for: .milliseconds(800))
                } else {
                    write("ronde agenda week \(i < 5 ? 1 : -1)")
                    NotificationCenter.default.post(name: Self.weekStep, object: i < 5 ? 1 : -1)
                }
                try? await Task.sleep(for: .milliseconds(1200))
            }
            write("ronde klaar")
            return
        }
        let views = WindowViews.shared
        let steps: [(String, () -> Void)] = [
            ("mail", { WindowRouter.show(mail: true) }),
            ("kolommen", { WindowRouter.showColumns() }),
            ("adresboek", { WindowRouter.showAddressBook() }),
            ("tijdlijn", { WindowRouter.showTimeline() }),
            ("zwoegbank", { WindowRouter.show(mail: false) }),
            ("maandagenda", { views.month = views.here }),
            ("zwoegbank", { WindowRouter.show(mail: false) }),
        ]
        for pass in 1...2 {
            for (name, action) in steps {
                write("ronde \(name) \(pass)")
                action()
                try? await Task.sleep(for: .milliseconds(2500))
            }
        }
        for delta in [1, 1, 1, -1, -1, -1] {
            write("ronde week \(delta > 0 ? "verder" : "terug")")
            NotificationCenter.default.post(name: Self.weekStep, object: delta)
            try? await Task.sleep(for: .milliseconds(1500))
        }
        for _ in 0..<4 {
            write("ronde agenda vergroten of verkleinen")
            AgendaResize.shared.toggle()
            try? await Task.sleep(for: .milliseconds(1500))
        }
        write("ronde zoeken")
        SearchStore.shared.text = "factuur"
        SearchStore.shared.openMode()
        try? await Task.sleep(for: .seconds(4))
        write("ronde zoeken dicht")
        SearchStore.shared.closeMode()
        SearchStore.shared.text = ""
        try? await Task.sleep(for: .milliseconds(1500))
        write("ronde klaar")
    }

    /// Testmodus, `-frameMeterRonde YES`: de app doet zelf een vaste ronde, zodat de meting niet afhangt van een
    /// testtool (die zelf haperingen geeft). Elke handeling staat als "ronde …" in het bestand, daarna "ronde klaar".
    /// Meten kan alleen met het scherm aan en ontgrendeld: anders tekent macOS niets en staat er geen enkel beeld.
    private func round() async {
        try? await Task.sleep(for: .seconds(9))
        if UserDefaults.standard.string(forKey: "frameMeterAlleen") == "tijdlijn" {
            await timelineRound()
            return
        }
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
            AgendaResize.shared.toggle()
            try? await Task.sleep(for: .milliseconds(1200))
        }
        write("ronde klaar")
    }

    /// Het tijdstip van de tijdlijn zetten (`object`: 0…1 langs de dag), voor de ronde hieronder.
    static let timelineTime = Notification.Name("werkbank.beeldmeter.tijdlijn")

    /// Testmodus, `-frameMeterAlleen tijdlijn` (op een echte dag: `-tijdlijnEcht YES -tijdlijnDag 2026-12-18`): hoe lang
    /// het opbouwen van de dag duurt, en daarna per beeld inzoomen, schuiven, uitzoomen en door de tijd gaan.
    private func timelineRound() async {
        let date = TimelineStore.testDay ?? Calendar.current.startOfDay(for: .now)
        let day = TimelineStore.shared.day(date)
        write("ronde tijdlijn dag vensters=\(day.windows.count) gekopieerd=\(day.clips.count)")
        for _ in 0..<3 {
            let begin = CACurrentMediaTime()
            _ = TimelineModel.build(day: day, date: date, context: Persistence.container.mainContext, revision: 0)
            write("ronde tijdlijn opbouw \(Int(((CACurrentMediaTime() - begin) * 1000).rounded())) ms")
        }
        write("ronde tijdlijn openen")
        if WindowViews.shared.timeline == nil { WindowRouter.showTimeline() }
        try? await Task.sleep(for: .milliseconds(2500))
        guard let viewport = TimelineViewport.active else { return write("ronde klaar (geen tijdlijn)") }
        let frame = Duration.milliseconds(16)
        // `-frameMeterDeel tijdstip`: alleen door de tijd gaan, acht keer (om één ding nauwkeurig te meten).
        let onlyTime = UserDefaults.standard.string(forKey: "frameMeterDeel") == "tijdstip"
        for pass in 1...(onlyTime ? 8 : 2) {
            if !onlyTime {
                write("ronde tijdlijn inzoomen \(pass)")
                for _ in 0..<110 {
                    viewport.zoom(by: 1.04, at: 0.6)
                    try? await Task.sleep(for: frame)
                }
                write("ronde tijdlijn schuiven \(pass)")
                for step in 0..<120 {
                    viewport.pan(points: step < 60 ? 16 : -16)
                    try? await Task.sleep(for: frame)
                }
                write("ronde tijdlijn uitzoomen \(pass)")
                for _ in 0..<110 {
                    viewport.zoom(by: 1 / 1.04, at: 0.4)
                    try? await Task.sleep(for: frame)
                }
            }
            write("ronde tijdlijn tijdstip \(pass)")
            for step in 0..<120 {
                NotificationCenter.default.post(name: Self.timelineTime, object: 0.2 + 0.6 * Double(step) / 120)
                try? await Task.sleep(for: frame)
            }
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
