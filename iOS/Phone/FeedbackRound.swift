import UIKit
import WerkbankCore

/// Een feedbackronde op de iPhone: houd het eiland twee seconden vast en de app neemt op. Je praat en tikt gewoon door
/// de app; elke tik krijgt een nummer, het moment en een schermfoto met de plek erop. Nog eens twee seconden op het
/// eiland stopt de ronde. Die komt als map in iCloud Drive (Werkbank/Verbeteringen/Ronde …): `ronde.md` met de tekst
/// ([n] achter het woord dat je zei toen je tikte) en per tik `n.jpg`. Claude leest die map op de Mac.
@MainActor
final class FeedbackRound: NSObject, UIGestureRecognizerDelegate {
    static let shared = FeedbackRound()
    /// Meer tikken dan dit krijgen geen schermfoto meer (geheugen).
    private static let maxShots = 60

    private weak var window: UIWindow?
    private weak var appState: AppState?
    private var hold: UILongPressGestureRecognizer?
    private var taps: TouchSpy?
    private var pill: UILabel?
    private var clock: Timer?
    private var startedAt: Date?
    private var marks: [FeedbackMark] = []
    private var shots: [Int: Data] = [:]

    /// Eén keer, zodra het venster er is.
    func install(appState: AppState) {
        self.appState = appState
        guard hold == nil, let window = Self.keyWindow() else { return }
        self.window = window
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
        hold.minimumPressDuration = 2
        hold.cancelsTouchesInView = false
        hold.delegate = self
        window.addGestureRecognizer(hold)
        self.hold = hold
    }

    private static func keyWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
    }

    /// Het eiland en de strook er direct omheen, bovenaan in het midden.
    private func isIsland(_ point: CGPoint) -> Bool {
        guard let window else { return false }
        // Iets ruimer dan het eiland zelf: aanrakingen óp het eiland komen niet altijd bij de app aan.
        return point.y < max(window.safeAreaInsets.top, 44) + 10 && abs(point.x - window.bounds.midX) < 100
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        isIsland(touch.location(in: window))
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        if startedAt == nil { Task { await start() } } else { Task { await stop() } }
    }

    // MARK: Opnemen

    private func start() async {
        guard let window else { return }
        guard PhoneDictation.isEnabled else {
            appState?.showToast("Zet Inspreken aan in Voorkeuren")
            return
        }
        if let failure = await PhoneDictation.shared.startRecording() {
            appState?.showToast(failure, seconds: 4)
            return
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        startedAt = Date()
        marks = []
        shots = [:]
        let spy = TouchSpy { [weak self] point in self?.tapped(at: point) }
        window.addGestureRecognizer(spy)
        taps = spy
        RecordDot.hide()
        showPill(in: window)
    }

    private func tapped(at point: CGPoint) {
        guard let window, let startedAt, !isIsland(point) else { return }
        let number = marks.count + 1
        marks.append(FeedbackMark(number: number, kind: .click, x: point.x / window.bounds.width,
                                  y: point.y / window.bounds.height, time: Date().timeIntervalSince(startedAt)))
        guard shots.count < Self.maxShots else { return }
        // Het scherm zoals het was toen de vinger neerkwam, met het nummer op de plek van de tik.
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { context in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            let ring = CGRect(x: point.x - 22, y: point.y - 22, width: 44, height: 44)
            UIColor.systemRed.setStroke()
            let path = UIBezierPath(ovalIn: ring)
            path.lineWidth = 3
            path.stroke()
            let label = "\(number)" as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 15),
                                                             .foregroundColor: UIColor.white]
            let size = label.size(withAttributes: attributes)
            let badge = CGRect(x: ring.maxX - 6, y: ring.minY - 10, width: max(size.width + 10, 22), height: 22)
            UIColor.systemRed.setFill()
            UIBezierPath(roundedRect: badge, cornerRadius: 11).fill()
            label.draw(at: CGPoint(x: badge.midX - size.width / 2, y: badge.midY - size.height / 2),
                       withAttributes: attributes)
            _ = context
        }
        shots[number] = image.cgImage.flatMap { ScreenshotEncoding.jpeg($0, maxWidth: 900, quality: 0.6) }
    }

    private func stop() async {
        guard let startedAt else { return }
        self.startedAt = nil
        if let taps { window?.removeGestureRecognizer(taps) }
        taps = nil
        clock?.invalidate()
        pill?.text = "  …  "
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        let samples = PhoneDictation.shared.stopRecording()
        let marks = self.marks, shots = self.shots
        let words = await PhoneDictation.shared.transcribeWords(samples)
        pill?.removeFromSuperview()
        pill = nil
        let text = FeedbackTranscript.text(words, marks: marks)
        guard !text.isEmpty else {
            appState?.showToast("Niets verstaan; ronde niet bewaard", seconds: 3)
            return
        }
        // De testmodus schrijft niet naar iCloud.
        if !TestMode.isOn { await WerkbankFolder.prepare() }
        let root = TestMode.isOn ? WerkbankFolder.local : WerkbankFolder.url
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "nl_NL")
        stamp.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let folder = root.appendingPathComponent("Verbeteringen/Ronde \(stamp.string(from: startedAt))", isDirectory: true)
        var lines = ["# Feedbackronde \(stamp.string(from: startedAt)) (iPhone, build \(BuildStamp.text))", "", text]
        if !marks.isEmpty {
            lines += ["", "## Tikken"]
            lines += marks.map { "- \($0.summary)" + (shots[$0.number] != nil ? " → \($0.number).jpg" : "") }
        }
        let note = Data(lines.joined(separator: "\n").utf8)
        let saved = await Task.detached(priority: .utility) { () -> Bool in
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (number, data) in shots { CloudFile.write(data, to: folder.appendingPathComponent("\(number).jpg")) }
            return CloudFile.write(note, to: folder.appendingPathComponent("ronde.md"))
        }.value
        appState?.showToast(saved ? "Ronde bewaard · \(marks.count) tikken" : "Ronde bewaren mislukt", seconds: 3)
    }

    // MARK: Lampje onder het eiland

    private func showPill(in window: UIWindow) {
        let label = UILabel()
        label.font = UIFont(name: "Geist-SemiBold", size: 13) ?? .boldSystemFont(ofSize: 13)
        label.textColor = .white
        // Rood: er wordt opgenomen.
        label.backgroundColor = UIColor.systemRed
        label.textAlignment = .center
        label.layer.cornerRadius = 13
        label.layer.masksToBounds = true
        label.isUserInteractionEnabled = false
        label.frame = CGRect(x: window.bounds.midX - 36, y: max(window.safeAreaInsets.top, 44) + 2, width: 72, height: 26)
        label.text = "● 0:00"
        window.addSubview(label)
        pill = label
        clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let startedAt = self.startedAt else { return }
                let seconds = Int(Date().timeIntervalSince(startedAt))
                self.pill?.text = "● \(seconds / 60):\(String(format: "%02d", seconds % 60))"
                if let pill = self.pill { self.window?.bringSubviewToFront(pill) }
            }
        }
    }
}

/// Het rode puntje bovenaan zolang de microfoon opneemt (inspreken van tijd, een taak of een verbetering). Het hangt aan
/// het venster, zodat het ook boven een opstelscherm of blad te zien is.
@MainActor
enum RecordDot {
    private static weak var dot: UIView?

    static func show() {
        guard dot == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard let window = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first else { return }
        let view = UIView(frame: CGRect(x: window.bounds.midX - 6, y: max(window.safeAreaInsets.top, 44) + 4,
                                        width: 12, height: 12))
        view.backgroundColor = .systemRed
        view.layer.cornerRadius = 6
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Opname loopt"
        window.addSubview(view)
        dot = view
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        UIView.animate(withDuration: 0.8, delay: 0, options: [.repeat, .autoreverse, .curveEaseInOut]) { view.alpha = 0.35 }
    }

    static func hide() {
        dot?.removeFromSuperview()
        dot = nil
    }
}

/// Ziet elke aanraking op het venster zonder haar op te eisen: de app werkt gewoon door.
private final class TouchSpy: UIGestureRecognizer {
    private let onTouch: (CGPoint) -> Void

    init(onTouch: @escaping (CGPoint) -> Void) {
        self.onTouch = onTouch
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first { onTouch(touch.location(in: view)) }
        state = .failed
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
}
