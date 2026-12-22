import AppKit
import ApplicationServices
import CoreGraphics
import WerkbankCore

/// De tijdlijn (⌘6): welk venster voor stond, TeamViewer-sessies, gesprekken en wat je kopieerde, per dag. Neemt op zolang
/// Zwoegbank draait, behalve in de klantversie en de testmodus (daar verzonnen dagen). Op deze Mac in
/// Application Support/Werkbank/Tijdlijn; een kopie (met de gesprekken van de iPhone) in iCloud Drive, Werkbank/Tijdlijn,
/// voor de tijdlijn op de iPhone.
@MainActor
@Observable
final class TimelineStore {
    static let shared = TimelineStore()

    /// Vandaag tot nu toe.
    private(set) var today = TimelineDay()
    @ObservationIgnored private(set) var todayDate = Calendar.current.startOfDay(for: .now)
    /// Vensternamen van andere apps (toestemming Schermopname); zonder die alleen de app.
    private(set) var hasWindowNames = CGPreflightScreenCaptureAccess()
    /// Wat je kopieert mag gelezen worden (Privacy › Plakken uit andere apps: Sta toe); anders alleen dat het gebeurde.
    private(set) var canReadClipboard = TimelineStore.clipboardAllowed

    @ObservationIgnored private var loaded: [Date: TimelineDay] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var dirty = false
    @ObservationIgnored private var away = false
    @ObservationIgnored private var clipCount = NSPasteboard.general.changeCount
    /// Laatste meting: voor de bron van wat je daarna kopieert.
    @ObservationIgnored private var lastFront: (pid: pid_t, title: String)?
    /// Wanneer vandaag voor het laatst naar iCloud ging.
    @ObservationIgnored private var exportedAt = Date.distantPast

    static let interval: TimeInterval = 5
    /// Zo lang niets aangeraakt: weg van de Mac (de minuten ervoor tellen dan ook niet).
    static let awayAfter: TimeInterval = 300

    // MARK: Lezen

    /// Testmodus, `-tijdlijnDag 2026-12-18`: de tijdlijn opent op die dag.
    static var testDay: Date? {
        guard TestMode.isOn else { return nil }
        let parts = (UserDefaults.standard.string(forKey: "tijdlijnDag") ?? "").split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    func day(_ date: Date) -> TimelineDay {
        let start = Calendar.current.startOfDay(for: date)
        if TestMode.isOn {
            // `-tijdlijnEcht YES`: de opgenomen dagen van deze Mac (alleen lezen), om weergave en snelheid op een echte
            // drukke dag te bekijken. Wat gekopieerd is staat er onleesbaar in.
            guard UserDefaults.standard.bool(forKey: "tijdlijnEcht") else { return TimelineTestData.day(start) }
            if let cached = loaded[start] { return cached }
            var day = Self.load(start)
            for index in day.clips.indices {
                day.clips[index].text = day.clips[index].text.map { String($0.map { $0.isWhitespace ? " " : "x" }) }
            }
            loaded[start] = day
            return day
        }
        if start == todayDate { return today }
        if let cached = loaded[start] { return cached }
        let day = Self.load(start)
        loaded[start] = day
        return day
    }

    /// Alle opgenomen dagen, om in te zoeken: vandaag uit het geheugen, de rest van schijf (buiten de hoofddraad, en
    /// daarna bewaard: een voorbije dag verandert niet meer).
    func allDays() async -> [(day: Date, record: TimelineDay)] {
        let calendar = Calendar.current
        if TestMode.isOn {
            return (0..<7).compactMap { offset in
                calendar.date(byAdding: .day, value: -offset, to: todayDate).map { ($0, TimelineTestData.day($0)) }
            }
        }
        let todayDate = todayDate, known = loaded
        let past = await Task.detached(priority: .userInitiated) { () -> [(day: Date, record: TimelineDay)] in
            let names = (try? FileManager.default.contentsOfDirectory(atPath: Self.folder?.path ?? "")) ?? []
            return names.compactMap { name -> (day: Date, record: TimelineDay)? in
                let parts = name.replacingOccurrences(of: ".json", with: "").split(separator: "-").compactMap { Int($0) }
                guard name.hasSuffix(".json"), parts.count == 3,
                      let day = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
                      day != todayDate else { return nil }
                return (day, known[day] ?? Self.load(day))
            }
        }.value
        for (day, record) in past where loaded[day] == nil { loaded[day] = record }
        return [(todayDate, today)] + past
    }

    /// Zoeken in alles wat vastligt (de tijdlijn en het gewone zoeken): alle dagen, en de gesprekken van de iPhone.
    func search(_ query: String) async -> [TimelineSearchHit] {
        let words = Timeline.searchWords(query)
        guard !words.isEmpty else { return [] }
        let days = await allDays()
        var found = await Task.detached(priority: .userInitiated) { Timeline.search(query, days: days) }.value
        let clients = TimelineClientCache.current()
        for call in PhoneCallHistory.shared.everything() {
            let name = call.name ?? clients.person(number: call.number) ?? call.number
            guard Timeline.matches(name + " " + call.number, words: words) else { continue }
            found.append(TimelineSearchHit(day: Calendar.current.startOfDay(for: call.start), start: call.start, end: call.end,
                                           kind: .call, app: call.service, title: name, total: call.end.timeIntervalSince(call.start)))
        }
        return found.sorted { $0.day != $1.day ? $0.day > $1.day : $0.start < $1.start }
    }

    private nonisolated static func load(_ start: Date) -> TimelineDay {
        file(for: start).flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(TimelineDay.self, from: $0) } ?? TimelineDay()
    }

    // MARK: Opnemen

    func start() {
        guard task == nil, !TestMode.isOn, !Klantversie.aan else { return }
        // Wat er vandaag al was (eerder gestart): verder opnemen, niet overschrijven.
        today = Self.load(todayDate)
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil,
                                               queue: .main) { _ in
            MainActor.assumeIsolated { TimelineStore.shared.save(now: true) }
        }
        // De dagen ervoor die nog niet in iCloud staan, als de gesprekken van de iPhone gelezen zijn.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            await self?.exportPast()
        }
        task = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                self.checkClipboard()
                tick += 1
                if tick % Int(Self.interval) == 0 { await self.sample() }
                if tick % 60 == 0 { self.save() }
            }
        }
    }

    private func sample() async {
        let now = Date.now
        if !Calendar.current.isDate(now, inSameDayAs: todayDate) {
            save()
            loaded[todayDate] = today
            todayDate = Calendar.current.startOfDay(for: now)
            today = TimelineDay()
        }
        let idle = IdleWatcher.secondsIdle
        let app = NSWorkspace.shared.frontmostApplication
        let front = app?.processIdentifier ?? -1
        // De beller lezen tot er een naam staat (een nummer kan nog een naam worden): via System Events kost dat een seconde.
        let needCaller = lastCall == nil || today.calls.last?.title.contains(where: \.isLetter) != true
        // De vensterlijst van het hele systeem kost tientallen milliseconden, toegankelijkheid soms meer: buiten de
        // hoofddraad.
        let (title, sessions, call) = await Task.detached { Self.windows(front: front, readCaller: needCaller) }.value
        // Een gesprek telt ook als je de Mac niet aanraakt.
        recordCall(call, at: now)
        if idle >= Self.awayAfter {
            if !away {
                away = true
                let since = now.addingTimeInterval(-idle)
                Timeline.cut(&today.windows, after: since)
                Timeline.cut(&today.teamViewer, after: since)
                dirty = true
            }
            return
        }
        away = false
        guard let app else { return }
        let bundleID = app.bundleIdentifier ?? ""
        let clean = Timeline.cleanTitle(title, bundleID: bundleID)
        lastFront = (front, clean)
        Timeline.record(app: app.localizedName ?? bundleID, bundleID: bundleID, title: clean, at: now,
                        input: idle < Self.interval, interval: Self.interval, into: &today.windows)
        for name in sessions {
            Timeline.record(app: "TeamViewer", title: name, at: now, input: false, interval: Self.interval,
                            concurrent: true, into: &today.teamViewer)
        }
        let names = CGPreflightScreenCaptureAccess()
        if names != hasWindowNames { hasWindowNames = names }
        dirty = true
    }

    /// De titel van het voorste venster van `front`, de namen van open TeamViewer-sessies en een lopend gesprek, uit één
    /// vensterlijst.
    private nonisolated static func windows(front: pid_t, readCaller: Bool) -> (String, [String], Call?) {
        let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        // De lijst staat van voor naar achter: het eerste gewone venster met een naam is het voorste.
        let title = list.first { window in
            (window[kCGWindowOwnerPID as String] as? Int).map(pid_t.init) == front
                && (window[kCGWindowLayer as String] as? Int) == 0
                && (window[kCGWindowIsOnscreen as String] as? Bool) == true
                && !((window[kCGWindowName as String] as? String) ?? "").isEmpty
        }?[kCGWindowName as String] as? String
        let call = callWindow(in: list).map { Call(window: $0.window, pid: $0.pid, caller: readCaller ? Self.caller(pid: $0.pid) : nil) }
        return (title ?? "", Array(Set(TeamViewerWatcher.sessionWindows(in: list).values)).sorted(), call)
    }

    // MARK: Bellen

    /// Nummer of naam van wie belt is te lezen (Privacy › Toegankelijkheid); anders alleen dat er gebeld werd.
    private(set) var canReadCallers = AXIsProcessTrusted()
    /// ContactDesktop (de softphone) staat op deze Mac: alleen dan de knop voor toegankelijkheid.
    static let hasSoftphone = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.electron.contactdesktop") != nil
    /// Het belvenster bij de vorige meting.
    @ObservationIgnored private var lastCall: Call?

    private struct Call { var window: Int; var pid: pid_t; var caller: String? }

    private func recordCall(_ call: Call?, at now: Date) {
        if let call {
            Timeline.recordCall(caller: call.caller, at: now, interval: Self.interval,
                                newCall: call.window != lastCall?.window, into: &today.calls)
            dirty = true
        } else if let pid = lastCall?.pid {
            Task.detached { Self.stopAccessibility(pid) }
        }
        lastCall = call
        let trusted = AXIsProcessTrusted()
        if trusted != canReadCallers { canReadCallers = trusted }
    }

    /// Het belvenster van ContactDesktop: één per gesprek, open zolang het loopt (ook kiezen en overgaan).
    /// shortcut: herkend aan de Nederlandse vensternaam, die alleen leesbaar is met toestemming Schermopname; een andere
    /// taal of softphone hier bijzetten.
    private nonisolated static func callWindow(in list: [[String: Any]]) -> (window: Int, pid: pid_t)? {
        for window in list where (window[kCGWindowOwnerName as String] as? String) == "ContactDesktop"
            && (window[kCGWindowName as String] as? String) == "Contact Desktop gesprek"
            && (window[kCGWindowIsOnscreen as String] as? Bool) == true {
            if let number = window[kCGWindowNumber as String] as? Int, let pid = window[kCGWindowOwnerPID as String] as? Int {
                return (number, pid_t(pid))
            }
        }
        return nil
    }

    /// Nummer of naam uit het belvenster. De sandbox laat Zwoegbank zelf geen andere app via toegankelijkheid lezen
    /// (18 dec getest: "kan niet voltooien"), dus doet System Events het, met de toegang Toegankelijkheid van
    /// Zwoegbank. ContactDesktop is een Electron-app: die bouwt zijn toegankelijkheidsboom pas als erom gevraagd wordt
    /// (`AXManualAccessibility`), dus de eerste meting van een gesprek geeft meestal nog niets.
    private nonisolated static func caller(pid: pid_t) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let lines = runSystemEvents(pid: pid, """
              try
                set value of attribute "AXManualAccessibility" to true
              end try
              if not (exists window "Contact Desktop gesprek") then return ""
              set output to ""
              -- Per onderdeel: rol en de eerste tekst uit AXValue, AXTitle of AXDescription. Alleen tekst: de AXValue van
              -- een kop is zijn niveau (een getal), dan telt de titel.
              repeat with e in (get entire contents of window "Contact Desktop gesprek")
                try
                  set t to ""
                  repeat with a in {"AXValue", "AXTitle", "AXDescription"}
                    if t is "" then
                      try
                        set v to value of attribute (contents of a) of e
                        if class of v is text then set t to v
                      end try
                    end if
                  end repeat
                  set output to output & (role of e) & tab & t & linefeed
                end try
              end repeat
              return output
            """)
        let texts = (lines ?? "").split(separator: "\n").compactMap { line -> (role: String, text: String)? in
            let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
            return parts.count == 2 ? (String(parts[0]), String(parts[1])) : nil
        }
        return Timeline.caller(in: texts)
    }

    /// Na het gesprek: ContactDesktop hoeft zijn toegankelijkheidsboom niet meer bij te houden.
    private nonisolated static func stopAccessibility(_ pid: pid_t) {
        guard AXIsProcessTrusted() else { return }
        _ = runSystemEvents(pid: pid, """
              try
                set value of attribute "AXManualAccessibility" to false
              end try
            """)
    }

    /// `body` binnen `tell` het proces `pid` in System Events; de eerste keer vraagt macOS of Zwoegbank System Events
    /// mag bedienen. Op de wachtrij van alle AppleScript van de app (`ContactsScript.queue`): één tegelijk.
    private nonisolated static func runSystemEvents(pid: pid_t, _ body: String) -> String? {
        let source = """
            tell application "System Events"
              with timeout of 5 seconds
                tell (first process whose unix id is \(pid))
            \(body)
                end tell
              end timeout
            end tell
            """
        return ContactsScript.queue.sync {
            var error: NSDictionary?
            return NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue
        }
    }

    /// Toegankelijkheid: in de sandbox vraagt macOS het niet zelf, dus Systeeminstellingen openen (Zwoegbank daar met +
    /// toevoegen).
    func askCallers() {
        if !AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
        canReadCallers = AXIsProcessTrusted()
    }

    // MARK: Klembord

    private static var clipboardAllowed: Bool {
        if #available(macOS 15.4, *) { return NSPasteboard.general.accessBehavior == .alwaysAllow }
        return true
    }

    private func checkClipboard() {
        let board = NSPasteboard.general
        guard board.changeCount != clipCount else { return }
        clipCount = board.changeCount
        let allowed = Self.clipboardAllowed
        if allowed != canReadClipboard { canReadClipboard = allowed }
        let types = board.types?.map(\.rawValue) ?? []
        let kind = Timeline.clipKind(types: types)
        guard kind != .skip, !types.isEmpty else { return }
        // De inhoud alleen lezen als dat zonder vraag mag: anders vraagt macOS het bij elke keer kopiëren.
        var text: String?
        if kind == .normal, allowed {
            if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
               !files.isEmpty {
                text = files.map(\.lastPathComponent).joined(separator: ", ")
            } else if let string = board.string(forType: .string) {
                text = Timeline.preview(string)
            } else if types.contains(where: { $0.hasPrefix("public.") && ($0.contains("image") || $0.contains("png") || $0.contains("tiff")) }) {
                text = "Afbeelding"
            }
        }
        let app = NSWorkspace.shared.frontmostApplication
        let title = lastFront?.pid == app?.processIdentifier ? lastFront?.title ?? "" : ""
        today.clips.append(TimelineClip(time: .now, text: text, concealed: kind == .concealed,
                                        app: app?.localizedName ?? "", title: title))
        dirty = true
    }

    // MARK: Toegang

    /// Vensternamen: de eerste keer vraagt macOS het zelf; daarna alleen nog via Systeeminstellingen.
    func askWindowNames() {
        if !CGRequestScreenCaptureAccess() {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
        hasWindowNames = CGPreflightScreenCaptureAccess()
    }

    /// Klembord: één keer lezen laat macOS de vraag stellen en zet Zwoegbank in de lijst Plakken uit andere apps; daar
    /// kies je Sta toe.
    func askClipboard() {
        _ = NSPasteboard.general.string(forType: .string)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard")!)
        canReadClipboard = Self.clipboardAllowed
    }

    // MARK: Voorstellen

    /// Overgeslagen voorstellen (`TimelineProposal.id`) per dag, in Tijdlijn/overgeslagen.json (testmodus: alleen in
    /// het geheugen). Twee weken bewaard.
    private(set) var skipped: [String: Set<String>] = TimelineStore.loadSkipped()
    /// De tijdlijn openen op deze dag (de knop Tijdlijn in Tijd schrijven).
    var requestedDate: Date?
    /// Met de dag: naar dit tijdstip (een treffer uit het gewone zoeken).
    @ObservationIgnored var requestedTime: Date?

    func skipped(on date: Date) -> Set<String> { skipped[Self.dayKey(date)] ?? [] }

    func skip(_ ids: [String], on date: Date) {
        guard !ids.isEmpty else { return }
        skipped[Self.dayKey(date), default: []].formUnion(ids)
        let oldest = Self.dayKey(Calendar.current.date(byAdding: .day, value: -14, to: .now) ?? .now)
        skipped = skipped.filter { $0.key >= oldest }
        saveSkipped()
    }

    func unskip(_ ids: [String], on date: Date) {
        skipped[Self.dayKey(date)]?.subtract(ids)
        saveSkipped()
    }

    private static var skippedFile: URL? { folder?.appendingPathComponent("overgeslagen.json") }

    private static func loadSkipped() -> [String: Set<String>] {
        guard !TestMode.isOn, let data = skippedFile.flatMap({ try? Data(contentsOf: $0) }),
              let stored = try? JSONDecoder().decode([String: [String]].self, from: data) else { return [:] }
        return stored.mapValues(Set.init)
    }

    private func saveSkipped() {
        guard !TestMode.isOn, let file = Self.skippedFile,
              let data = try? JSONEncoder().encode(skipped.mapValues { $0.sorted() }) else { return }
        try? data.write(to: file, options: .atomic)
    }

    // MARK: Bewaren

    private nonisolated static var folder: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let folder = base.appendingPathComponent("Werkbank/Tijdlijn", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// jjjj-mm-dd in de tijdzone van de Mac (niet in UTC: dan klopt de dag 's avonds en 's nachts niet).
    private nonisolated static func dayKey(_ day: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private nonisolated static func file(for day: Date) -> URL? { folder?.appendingPathComponent(dayKey(day) + ".json") }

    /// `now`: meteen schrijven (bij afsluiten); anders buiten de hoofddraad.
    func save(now: Bool = false) {
        guard dirty, let file = Self.file(for: todayDate) else { return }
        dirty = false
        let snapshot = today
        let write = { @Sendable in
            if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: file, options: .atomic) }
        }
        if now { write() } else { Task.detached(priority: .utility, operation: write) }
        // iCloud hooguit elke vijf minuten (en bij afsluiten of een nieuwe dag).
        if now || Date.now.timeIntervalSince(exportedAt) >= 300 || !Calendar.current.isDateInToday(todayDate) {
            exportedAt = .now
            export(todayDate, snapshot)
        }
    }

    // MARK: Voor de iPhone

    /// De dag in iCloud Drive (Werkbank/Tijdlijn/jjjj-mm-dd.json), met de gesprekken van de iPhone erbij: die kan de
    /// iPhone zelf niet lezen.
    private func export(_ day: Date, _ record: TimelineDay) {
        guard !TestMode.isOn, !Klantversie.aan else { return }
        var record = record
        let end = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day
        let clients = TimelineClientCache.current()
        record.calls += PhoneCallHistory.shared.calls(from: day, to: end).map { call in
            TimelineSpan(start: call.start, end: call.end, app: call.service,
                         title: call.name ?? clients.person(number: call.number) ?? call.number)
        }
        guard let data = try? JSONEncoder().encode(record) else { return }
        let name = Self.dayKey(day) + ".json"
        Task {
            await WerkbankFolder.prepare()
            guard let folder = WerkbankFolder.iCloud?.appendingPathComponent("Tijdlijn", isDirectory: true) else { return }
            await Task.detached(priority: .utility) {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                CloudFile.write(data, to: folder.appendingPathComponent(name))
            }.value
        }
    }

    /// De laatste dertig dagen met iets erin die nog niet in iCloud staan.
    private func exportPast() async {
        guard !TestMode.isOn, !Klantversie.aan else { return }
        await WerkbankFolder.prepare()
        guard let folder = WerkbankFolder.iCloud?.appendingPathComponent("Tijdlijn", isDirectory: true) else { return }
        let calendar = Calendar.current
        for offset in 1...30 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: todayDate) else { continue }
            let name = Self.dayKey(day) + ".json"
            let there = [name, "." + name + ".icloud"].contains {
                FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
            }
            guard !there else { continue }
            let record = self.day(day)
            let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            guard !record.windows.isEmpty || !record.calls.isEmpty || !record.clips.isEmpty
                || !PhoneCallHistory.shared.calls(from: day, to: next).isEmpty else { continue }
            export(day, record)
        }
    }
}
