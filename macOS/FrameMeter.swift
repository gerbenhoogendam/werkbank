import AppKit
import QuartzCore

/// Meet haperingen van de hoofddraad (doet niets zonder het argument): start met `-frameMeter <bestand>`. Elke seconde komt er een regel bij met het
/// aantal beelden, het langste beeld (ms) en hoeveel beelden langer dan 1/60 s duurden; elk traag beeld en elke klik,
/// toets of schuifbeweging krijgt een eigen regel, zodat te zien is wat de hapering gaf.
@MainActor
final class FrameMeter: NSObject {
    static let shared = FrameMeter()

    private var link: CADisplayLink?
    private var handle: FileHandle?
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
              FileManager.default.createFile(atPath: path, contents: nil),
              let screen = NSScreen.main else { return }
        handle = FileHandle(forWritingAtPath: path)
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
    }

    private func write(_ text: String) {
        handle?.write(Data("\(clock.string(from: .now)) \(text)\n".utf8))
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
